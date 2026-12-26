--[[
    BILLIARD EXTENDED LINE v18.4.0 — DIAGNOSTIC FIRST + PRO FIX
    Title: GATAA BILYARD ALAM VC
]]

local _print = function(...) end
local _warn  = function(...) end

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players           = game:GetService("Players")
local RunService        = game:GetService("RunService")
local UserInputService  = game:GetService("UserInputService")

local LocalPlayer = Players.LocalPlayer
local IS_MOBILE = UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled

-- ══════════════════════════════════════════════════════
-- 1. BUAT UI LANGSUNG (TANPA PCALL YANG NYEMBUNYIIN ERROR)
-- ══════════════════════════════════════════════════════
local PG = LocalPlayer:FindFirstChildOfClass("PlayerGui")
if not PG then
    PG = LocalPlayer:WaitForChild("PlayerGui", 10)
end
if not PG then
    warn("[Line] FATAL: PlayerGui nil")
    return
end

local oldGui = PG:FindFirstChild("_zg")
if oldGui then oldGui:Destroy() end

local gui = Instance.new("ScreenGui")
gui.Name = "_zg"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.Enabled = true
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
gui.DisplayOrder = 999999

local main = Instance.new("Frame")
main.Name = "Main"
main.Size = UDim2.fromOffset(280, 170)
main.Position = IS_MOBILE and UDim2.new(0, 12, 0, 66) or UDim2.new(0, 20, 0, 20)
main.BackgroundColor3 = Color3.fromRGB(25, 25, 30)
main.BackgroundTransparency = 0.08
main.BorderSizePixel = 0
main.Active = true
main.Visible = true
main.Parent = gui

local corner = Instance.new("UICorner")
corner.CornerRadius = UDim.new(0, 10)
corner.Parent = main

local stroke = Instance.new("UIStroke")
stroke.Color = Color3.fromRGB(0, 255, 255)
stroke.Thickness = 1
stroke.Transparency = 0.5
stroke.Parent = main

-- manual drag (dibungkus pcall biar gak pernah bikin UI gagal)
pcall(function()
    local dragging, dragInput, dragStart, startPos = false, nil, nil, nil
    main.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1
            or input.UserInputType == Enum.UserInputType.Touch then
            dragging = true
            dragStart = input.Position
            startPos = main.Position
            input.Changed:Connect(function()
                if input.UserInputState == Enum.UserInputState.End then
                    dragging = false
                end
            end)
        end
    end)
    main.InputChanged:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseMovement
            or input.UserInputType == Enum.UserInputType.Touch then
            dragInput = input
        end
    end)
    UserInputService.InputChanged:Connect(function(input)
        if dragging and input == dragInput then
            local delta = input.Position - dragStart
            main.Position = UDim2.new(
                startPos.X.Scale, startPos.X.Offset + delta.X,
                startPos.Y.Scale, startPos.Y.Offset + delta.Y
            )
        end
    end)
end)

-- auto scale
pcall(function()
    local ms = Instance.new("UIScale")
    ms.Parent = main
    local cam = workspace.CurrentCamera
    local function recalc()
        if not cam then return end
        local vp = cam.ViewportSize
        local s = math.min(vp.X, vp.Y)
        if s < 450 then ms.Scale = 0.62
        elseif s < 650 then ms.Scale = 0.72
        elseif s < 900 then ms.Scale = 0.85
        else ms.Scale = 1 end
    end
    recalc()
    if cam then
        cam:GetPropertyChangedSignal("ViewportSize"):Connect(recalc)
    end
end)

local title = Instance.new("TextLabel")
title.Size = UDim2.new(1, -75, 0, 32)
title.Position = UDim2.fromOffset(10, 0)
title.BackgroundTransparency = 1
title.Text = "GATAA BILYARD ALAM VC"
title.TextColor3 = Color3.fromRGB(0, 255, 255)
title.TextSize = 13
title.Font = Enum.Font.GothamBold
title.TextXAlignment = Enum.TextXAlignment.Left
title.Parent = main

local minBtn = Instance.new("TextButton")
minBtn.Size = UDim2.fromOffset(28, 28)
minBtn.Position = UDim2.new(1, -64, 0, 2)
minBtn.BackgroundColor3 = Color3.fromRGB(60, 60, 70)
minBtn.Text = "-"
minBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
minBtn.Font = Enum.Font.GothamBold
minBtn.TextSize = 16
minBtn.Parent = main
Instance.new("UICorner", minBtn).CornerRadius = UDim.new(0, 6)

local closeBtn = Instance.new("TextButton")
closeBtn.Size = UDim2.fromOffset(28, 28)
closeBtn.Position = UDim2.new(1, -32, 0, 2)
closeBtn.BackgroundColor3 = Color3.fromRGB(180, 50, 50)
closeBtn.Text = "X"
closeBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
closeBtn.Font = Enum.Font.GothamBold
closeBtn.TextSize = 16
closeBtn.Parent = main
Instance.new("UICorner", closeBtn).CornerRadius = UDim.new(0, 6)

local toggle = Instance.new("TextButton")
toggle.Size = UDim2.new(1, -20, 0, 44)
toggle.Position = UDim2.fromOffset(10, 48)
toggle.BackgroundColor3 = Color3.fromRGB(40, 150, 90)
toggle.Text = "ON"
toggle.TextColor3 = Color3.fromRGB(255, 255, 255)
toggle.Font = Enum.Font.GothamBold
toggle.TextSize = 18
toggle.Parent = main
Instance.new("UICorner", toggle).CornerRadius = UDim.new(0, 8)

local status = Instance.new("TextLabel")
status.Size = UDim2.new(1, -20, 0, 40)
status.Position = UDim2.fromOffset(10, 96)
status.BackgroundTransparency = 1
status.Text = "UI OK. Menunggu modul..."
status.TextColor3 = Color3.fromRGB(200, 200, 200)
status.TextSize = 11
status.Font = Enum.Font.Gotham
status.TextWrapped = true
status.Parent = main

local restore = Instance.new("TextButton")
restore.Size = UDim2.fromOffset(180, 30)
restore.Position = UDim2.fromOffset(10, 48)
restore.BackgroundColor3 = Color3.fromRGB(45, 45, 55)
restore.Text = "Buka Panel"
restore.TextColor3 = Color3.fromRGB(255, 255, 255)
restore.Font = Enum.Font.GothamBold
restore.TextSize = 12
restore.Visible = false
restore.Parent = main
Instance.new("UICorner", restore).CornerRadius = UDim.new(0, 8)

-- Induk ke PlayerGui paling akhir (seperti tes kotak merah)
gui.Parent = PG

local function setStatus(txt, isErr)
    status.Text = tostring(txt)
    status.TextColor3 = isErr and Color3.fromRGB(255, 90, 90) or Color3.fromRGB(200, 200, 200)
end

local function setEnabledVisual(on)
    toggle.Text = on and "ON" or "OFF"
    toggle.BackgroundColor3 = on and Color3.fromRGB(40, 150, 90) or Color3.fromRGB(45, 45, 55)
end

local function setMinimized(min)
    toggle.Visible = not min
    status.Visible = not min
    restore.Visible = min
    main.Size = min and UDim2.fromOffset(280, 84) or UDim2.fromOffset(280, 170)
end

minBtn.MouseButton1Click:Connect(function() setMinimized(true) end)
restore.MouseButton1Click:Connect(function() setMinimized(false) end)

-- ══════════════════════════════════════════════════════
-- 2. LOAD MODUL & ENGINE DI TASK.SPAWN (TIDAK PERNAH RETURN DI ATAS)
-- ══════════════════════════════════════════════════════
local T = {
    ASSUMED_POWER = 0.70, MIN_FALLBACK_POWER = 0.70,
    SPIN_X = 0, SPIN_Y = 0,
    LINE_SECONDS = 8.0, RT_MIN_INTERVAL = 0.016, RT_CPU_SHARE = 0.25,
    HIDE_GRACE = 0.25, DEBOUNCE = 0.06, DETECT_INTERVAL = 0.5,
    SHOW_HUD = true, MAX_RAIL_BOUNCES = 8, SLIDE_SAMPLES = 4,
    POCKET_COMMIT_DELAY = 0.10, BEAM_POS_TOLERANCE = 0.10,
    CUE_CONSISTENCY_R = 0.5, POWER_SMOOTH_WINDOW = 3,
}

local C = {
    CUE = Color3.fromRGB(255,255,255), AFTER = Color3.fromRGB(0,210,255),
    OBJ = Color3.fromRGB(255,170,40), RING = Color3.fromRGB(160,160,160),
    RING_A = Color3.fromRGB(50,255,90), TARGET = Color3.fromRGB(90,200,80),
    BAD = Color3.fromRGB(235,60,60),
    W_MAIN = 0.15, W_AFTER = 0.12, W_OBJ = 0.15,
}

local LIVE = { myTableId=nil, balls=nil, activeIds=nil, mode=nil, level=nil, target=nil, updateTime=0 }
local CACHE = { capturedBalls=nil, capturedPrimary=false, byView={}, scanned={}, lastScan={} }
local DET = {
    R = { mode=8, modeSrc="default", group="Open", groupSrc="default", set={}, count=0, key="8|Open" },
    guiMode=nil, guiGroup=nil, guiPro=nil, inferMode=nil, prevCount=0,
    manualMode=nil, manualGroup=nil,
}
local ST = {
    lastData=nil, guideOn=false, offSince=nil, needNativeHide=false,
    cueMatched=false, mismatchSince=nil, active=true,
    curSig=nil, sigTime=0, failSig=nil, lastDetect=0, drawn=false,
    sourceName=nil, update=nil, lastView=nil, lastPredict=nil,
    lastHideCheck=0,
}
local PWR = {
    manualPower=nil, curPower=0.70, curPowerSrc="tebakan",
    label=nil, lastFind=-10, livePct=0, peakPct=0, lastShotPower=nil,
    history={}, histIdx=1,
}
for i = 1, T.POWER_SMOOTH_WINDOW do PWR.history[i] = 0 end

local SIM = {
    token=0, runningSig=nil, failedSig=nil,
    good=nil, goodSig=nil, goodTime=0, drawnD=nil,
    lastRT=0, rtInterval=T.RT_MIN_INTERVAL, rtEma=0, rtHorizon=T.LINE_SECONDS, lastAdj=0,
    stats = { sims=0, simFails=0, quick=0, redraws=0, simMs=0, maxMs=0 },
}

local BEAM = {
    folder=nil, segs={}, dots={}, MAX_SEGS=140, MAX_DOTS=70,
    si=0, di=0, prevSi=0, prevDi=0, pocketParts={}, pocketState={},
}

local GUI_HUD = { hudGui=nil, hudLabel=nil, hudShown=false, hudLast=nil }
local hookedPhysics, hookedView = {}, {}
local frameConn = nil
local origShow, origHide, origSimulate, ORIG_MAXTIME, CAN_MUTATE
local BilliardConfig, Physics, TableView
local FastSim = {}
local FAST_OK, _FAST_WHY = false, ""
local CFG, RollDrag, u146, Radius, Pockets

-- Fungsi-fungsi utama (didefinisikan di scope atas agar bisa dipakai task.spawn)
local applyViewHide
local runSync
local getBallGroup
local t2w
local parseFlatBalls
local isPlayerInGame
local readXY
local looksLikeBalls
local extractBalls
local isBallActiveFlag
local isConsistent
local findInView
local currentBallSource
local snapshot
local up
local groupOfWord
local otherGroup
local fmtToPattern
local isMine
local guiRoot
local visibleTexts
local cardGroup
local scanGui
local isProMode
local updateRules
local makeCtx
local makeLegal
local hudText
local setHud
local updatePocketRings
local hideAll
local beginFrame
local endFrame
local useSeg
local useDot
local keyPos
local addSegments
local buildDraw
local drawPaths
local drawQuick
local findPowerLabel
local updatePower
local effectivePower
local simulate
local computeSig
local visualSame
local getBallsForPredict
local applyGuideData
local captureGuideCall
local cleanup
local setEnabled

local function safeSpawnSetup()
    setStatus("Loading Config...")
    local okRoot, rootMod = pcall(function()
        return ReplicatedStorage:WaitForChild("MiniGames", 10)
    end)
    if not (okRoot and rootMod) then error("MiniGames tidak ditemukan") end

    local billMod = rootMod:WaitForChild("Billiard", 10)
    if not billMod then error("Folder Billiard tidak ditemukan") end

    setStatus("Loading Config & Physics...")
    BilliardConfig = require(billMod:WaitForChild("Config", 10))
    Physics = require(billMod:WaitForChild("Physics", 10))

    setStatus("Loading TableView...")
    local ps = LocalPlayer:WaitForChild("PlayerScripts", 10)
    local mg = ps:WaitForChild("MiniGames", 10)
    local bl = mg:WaitForChild("Billiard", 10)
    TableView = require(bl:WaitForChild("TableView", 10))

    setStatus("Init engine...")

    CFG = Physics.Physics or BilliardConfig.Physics
    RollDrag = CFG.RollDrag
    u146 = CFG.RollFriction / CFG.RollDrag
    Radius = Physics.Radius
    Pockets = Physics.Pockets

    local function pickNum(v, def)
        if type(v) == "number" and v > 0 then return v end
        return def
    end

    local ORIGINAL_VIEW = {
        ObjectLine = pickNum(BilliardConfig.View.ObjectLine, 1.8),
        CueLine    = pickNum(BilliardConfig.View.CueLine, 1.1),
        GuideWidth = pickNum(BilliardConfig.View.GuideWidth, 0.05),
        GuideColor = BilliardConfig.View.GuideColor,
    }

    applyViewHide = function(on)
        if on then
            BilliardConfig.View.ObjectLine = 0
            BilliardConfig.View.CueLine    = 0
            BilliardConfig.View.GuideWidth = 0
        else
            BilliardConfig.View.ObjectLine = ORIGINAL_VIEW.ObjectLine
            BilliardConfig.View.CueLine    = ORIGINAL_VIEW.CueLine
            BilliardConfig.View.GuideWidth = ORIGINAL_VIEW.GuideWidth
            BilliardConfig.View.GuideColor = ORIGINAL_VIEW.GuideColor
        end
    end

    origSimulate = Physics.Simulate
    if type(origSimulate) ~= "function" then error("Physics.Simulate tidak ada") end

    ORIG_MAXTIME = CFG.MaxTime
    CAN_MUTATE = pcall(function() CFG.MaxTime = ORIG_MAXTIME end)

    runSync = function(map, dx, dy, horizon, power)
        local t0 = os.clock()
        pcall(function() CFG.MaxTime = horizon end)
        local ok, res = pcall(origSimulate, map, {
            DirX=dx, DirY=dy, Power=power or T.ASSUMED_POWER, SpinX=T.SPIN_X, SpinY=T.SPIN_Y,
        })
        pcall(function() CFG.MaxTime = ORIG_MAXTIME end)
        return ok, res, os.clock() - t0
    end

    -- FAST SIM
    do
        local sqrt, abs, log, exp, huge = math.sqrt, math.abs, math.log, math.exp, math.huge
        local TB, PH = BilliardConfig.Table, BilliardConfig.Physics
        local HalfX, HalfY = Physics.HalfX, Physics.HalfY
        local R = Physics.Radius
        local CM, SM = TB.CornerMouth, TB.SideMouth
        local Pk, Jaws = Physics.Pockets, Physics.Jaws
        local SF, RD = PH.SlideFriction, PH.RollDrag
        local U146 = PH.RollFriction / PH.RollDrag
        local STEP = 1 / PH.StepRate
        local D = 2 * R
        local D2 = D * D
        local U12 = D + (PH.ContactSlop or 0.003)
        local U13 = U12 * U12
        local RAILB, RAILH, RAILHS, GRIP = PH.RailBounce, PH.RailBounceHard, PH.RailHardSpeed, PH.RailGrip
        local JAWB, BALLB = PH.JawBounce, PH.BallBounce
        local SIDEF, SIDED, OUTM = PH.SideFactor, PH.SideDecay, PH.OutMargin
        local MINS, MAXS, SPINR = PH.MinSpeed, PH.MaxSpeed, PH.SpinRoll
        local NPK, NJAW = #Pk, #Jaws

        local alive, stopped = {}, {}
        local T0, X0, Y0, VX0, VY0, AX, AY, SX0, SY0, TEND = {}, {}, {}, {}, {}, {}, {}, {}, {}, {}
        local CX, CY, CVX, CVY, CSX, CSY = {}, {}, {}, {}, {}, {}
        local keys, nkeys, pots, first, curT, spinXv
        local moving = {}
        local cand, nc = {}, 0

        local function emit(i, imp)
            local n = nkeys
            keys[n+1]=i; keys[n+2]=T0[i]; keys[n+3]=X0[i]; keys[n+4]=Y0[i]
            keys[n+5]=VX0[i]; keys[n+6]=VY0[i]; keys[n+7]=AX[i]; keys[n+8]=AY[i]
            keys[n+9]=SX0[i]; keys[n+10]=SY0[i]; keys[n+11]=imp or 0
            nkeys = n + 11
        end

        local function rekey(i, t, x, y, vx, vy, sx, sy, imp)
            local slx, sly = vx - sx, vy - sy
            local slip = sqrt(slx*slx + sly*sly)
            T0[i]=t; X0[i]=x; Y0[i]=y; VX0[i]=vx; VY0[i]=vy
            if not (slip > 1e-6) then
                local sp = sqrt(vx*vx + vy*vy)
                AX[i]=0; AY[i]=0; SX0[i]=vx; SY0[i]=vy
                if not (sp > 1e-6) then
                    VX0[i]=0; VY0[i]=0; SX0[i]=0; SY0[i]=0
                    TEND[i]=huge; stopped[i]=true
                else
                    TEND[i]=t + log((sp+U146)/U146)/RD; stopped[i]=false
                end
            else
                AX[i]=-SF*slx/slip; AY[i]=-SF*sly/slip
                SX0[i]=sx; SY0[i]=sy
                TEND[i]=t + slip/(3.5*SF); stopped[i]=false
            end
            CX[i]=x; CY[i]=y; CVX[i]=VX0[i]; CVY[i]=VY0[i]; CSX[i]=SX0[i]; CSY[i]=SY0[i]
            if imp ~= nil then emit(i, imp) end
        end

        local function sample(i, t)
            local dt = t - T0[i]
            local ax, ay = AX[i], AY[i]
            if ax == 0 and ay == 0 then
                local vx, vy = VX0[i], VY0[i]
                local sp = sqrt(vx*vx + vy*vy)
                if not (sp > 0) then
                    CX[i]=X0[i]; CY[i]=Y0[i]; CVX[i]=0; CVY[i]=0; CSX[i]=0; CSY[i]=0; return
                end
                local dist, spd
                if dt > 0 then
                    local tt = dt
                    if dt >= (TEND[i]-T0[i])-1e-9 then
                        local tstop = log((sp+U146)/U146)/RD
                        if tstop <= dt then tt = tstop end
                    end
                    local e = exp(-RD*tt)
                    dist = (sp+U146)*(1-e)/RD - U146*tt
                    spd = (sp+U146)*e - U146
                    if spd < 0 then spd = 0 end
                else dist, spd = 0, sp end
                local ux, uy = vx/sp, vy/sp
                CX[i]=X0[i]+ux*dist; CY[i]=Y0[i]+uy*dist
                local cvx, cvy = ux*spd, uy*spd
                CVX[i]=cvx; CVY[i]=cvy; CSX[i]=cvx; CSY[i]=cvy
            else
                CX[i]=X0[i]+VX0[i]*dt+0.5*ax*dt*dt
                CY[i]=Y0[i]+VY0[i]*dt+0.5*ay*dt*dt
                CVX[i]=VX0[i]+ax*dt; CVY[i]=VY0[i]+ay*dt
                CSX[i]=SX0[i]-2.5*ax*dt; CSY[i]=SY0[i]-2.5*ay*dt
            end
        end

        local function bounce(i, nx, ny, coef)
            local vx, vy = CVX[i], CVY[i]
            local vn = vx*nx + vy*ny
            if vn >= 0 then return false end
            local f = -vn / RAILHS
            if f > 1 then f = 1 end
            local b = coef - (coef - RAILH) * f
            local tx, ty = -ny, nx
            local vt = vx*tx + vy*ty
            local st = CSX[i]*tx + CSY[i]*ty
            vt = vt * GRIP
            if i == 0 and spinXv ~= 0 then
                vt = vt + spinXv * -vn * SIDEF
                spinXv = spinXv * SIDED
            end
            rekey(i, curT, CX[i], CY[i], tx*vt - nx*vn*b, ty*vt - ny*vn*b, tx*st, ty*st, vn)
            return true
        end

        local function contactBack(a, b)
            local dx = CX[b]-CX[a]; local dy = CY[b]-CY[a]
            local dvx = CVX[b]-CVX[a]; local dvy = CVY[b]-CVY[a]
            local reach = U12 + (abs(dvx)+abs(dvy))*STEP
            if reach <= abs(dx) or reach <= abs(dy) then return nil end
            local d2 = dx*dx+dy*dy; local v2 = dvx*dvx+dvy*dvy; local pv = dx*dvx+dy*dvy
            local tb
            if not (d2 < D2) then
                if v2 > 1e-6 and pv > 0 then
                    local disc = pv*pv - v2*(d2-D2)
                    if disc > 0 then tb = (pv+sqrt(disc))/v2 end
                end
            elseif not (v2 > 1e-6) then tb = 0
            else tb = (pv+sqrt(pv*pv + v2*(D2-d2)))/v2 end
            if not tb then
                if D2 <= d2 and pv < 0 and v2 > 1e-6 and d2 - pv*pv/v2 < D2 then return nil end
                if not (d2 < U13) then
                    if v2 > 1e-6 and pv > 0 then
                        local disc = pv*pv - v2*(d2-U13)
                        if disc > 0 then tb = (pv+sqrt(disc))/v2 end
                    end
                elseif not (v2 > 1e-6) then tb = 0
                else tb = (pv+sqrt(pv*pv + v2*(U13-d2)))/v2 end
            end
            if not tb then return nil end
            if U13 <= d2 and STEP < tb then return nil end
            if tb > STEP then tb = STEP end
            local back = tb
            local m1, m2 = curT-T0[a], curT-T0[b]
            if m1 < back then back = m1 end
            if m2 < back then back = m2 end
            if back < 0 then back = 0 end
            return back, tb
        end

        local function nearestPocket(x, y)
            local bi, bd = 1, huge
            for i=1,NPK do
                local p=Pk[i]; local dx,dy=x-p[1], y-p[2]; local d=dx*dx+dy*dy
                if d<bd then bi,bd=i,d end
            end
            return bi
        end

        local function pot(k, pocket)
            alive[k]=false; stopped[k]=true
            pots[#pots+1] = { Ball=k, Pocket=pocket, T=curT }
        end

        function FastSim.run(balls, params, horizon)
            keys, nkeys, pots, first, curT = {}, 0, {}, nil, 0
            nc = 0
            for i=0,15 do
                local b=balls[i]
                if b then
                    alive[i]=true; stopped[i]=true
                    T0[i]=0; X0[i]=b.x; Y0[i]=b.y
                    VX0[i]=0; VY0[i]=0; AX[i]=0; AY[i]=0; SX0[i]=0; SY0[i]=0
                    TEND[i]=huge; CX[i]=b.x; CY[i]=b.y; CVX[i]=0; CVY[i]=0; CSX[i]=0; CSY[i]=0
                else alive[i]=false; stopped[i]=true end
            end

            local dx, dy = params.DirX or 1, params.DirY or 0
            local len = sqrt(dx*dx+dy*dy)
            if len <= 0 then dx,dy,len = 1,0,1 end
            dx,dy = dx/len, dy/len
            local pw = params.Power or 0
            if pw < 0 then pw=0 elseif pw > 1 then pw=1 end
            local speed = MINS + (MAXS-MINS)*pw
            local sxp = params.SpinX or 0
            if sxp < -1 then sxp=-1 elseif sxp > 1 then sxp=1 end
            spinXv = sxp
            local syp = params.SpinY or 0
            if syp < -1 then syp=-1 elseif syp > 1 then syp=1 end
            if alive[0] then
                local s3 = speed*SPINR*syp
                rekey(0, 0, CX[0], CY[0], dx*speed, dy*speed, dx*s3, dy*s3, 0)
            end

            local maxT = horizon or PH.MaxTime
            while curT < maxT do
                curT = curT + STEP
                local t = curT
                local nm = 0
                for j=0,15 do
                    if alive[j] and not stopped[j] then
                        while TEND[j] <= t do
                            local te = TEND[j]
                            sample(j, te)
                            if AX[j] ~= 0 or AY[j] ~= 0 then
                                rekey(j, te, CX[j], CY[j], CVX[j], CVY[j], CVX[j], CVY[j], 0)
                            else
                                T0[j]=te; X0[j]=CX[j]; Y0[j]=CY[j]
                                VX0[j]=0; VY0[j]=0; AX[j]=0; AY[j]=0; SX0[j]=0; SY0[j]=0
                                TEND[j]=huge; stopped[j]=true
                                CVX[j]=0; CVY[j]=0; CSX[j]=0; CSY[j]=0
                                emit(j, 0)
                            end
                        end
                        if not stopped[j] then sample(j, t); nm=nm+1; moving[nm]=j end
                    end
                end
                if nm == 0 then break end

                for m=1,nm do
                    local k=moving[m]; local x,y=CX[k],CY[k]
                    if abs(x) > HalfX-1.6 or abs(y) > HalfY-1.6 then
                        for pi=1,NPK do
                            local p=Pk[pi]; local ddx,ddy=x-p[1],y-p[2]
                            if ddx*ddx+ddy*ddy < p[3]*p[3] then pot(k,pi); break end
                        end
                        if alive[k] and (HalfX+OUTM < abs(x) or HalfY+OUTM < abs(y)) then
                            pot(k, nearestPocket(x,y))
                        end
                    end
                end

                for m=1,nm do
                    local i=moving[m]
                    if alive[i] and not stopped[i] then
                        local x,y=CX[i],CY[i]
                        if abs(x) >= HalfX-R or abs(y) >= HalfY-R then
                            if x > HalfX-R then
                                if CVX[i] > 0 and not (HalfY-CM < abs(y)) then
                                    CX[i]=2*(HalfX-R)-x; bounce(i,-1,0,RAILB)
                                end
                            elseif x < -HalfX+R and CVX[i] < 0 then
                                if not (HalfY-CM < abs(y)) then
                                    CX[i]=2*(-HalfX+R)-x; bounce(i,1,0,RAILB)
                                end
                            end
                            local y2,xx=CY[i],CX[i]
                            if y2 > HalfY-R and CVY[i] > 0 then
                                if not (abs(xx) > HalfX-CM or abs(xx) < SM) then
                                    CY[i]=2*(HalfY-R)-y2; bounce(i,0,-1,RAILB)
                                end
                            elseif y2 < -HalfY+R and CVY[i] < 0 then
                                if not (abs(xx) > HalfX-CM or abs(xx) < SM) then
                                    CY[i]=2*(-HalfY+R)-y2; bounce(i,0,1,RAILB)
                                end
                            end
                            for j=1,NJAW do
                                local jw=Jaws[j]; local jdx,jdy=CX[i]-jw[1],CY[i]-jw[2]
                                local d2=jdx*jdx+jdy*jdy
                                if d2 < R*R and d2 > 0 then
                                    local dist=sqrt(d2); local nx,ny=jdx/dist,jdy/dist
                                    if CVX[i]*nx+CVY[i]*ny < 0 then
                                        CX[i]=jw[1]+nx*R; CY[i]=jw[2]+ny*R
                                        bounce(i,nx,ny,JAWB); break
                                    end
                                end
                            end
                        end
                    end
                end

                nc = 0
                for m=1,nm do
                    local a=moving[m]
                    if alive[a] and not stopped[a] then
                        local ax_,ay_=CX[a],CY[a]; local avx,avy=CVX[a],CVY[a]
                        for o=0,15 do
                            if o ~= a and alive[o] and (stopped[o] or a < o) then
                                local ddx,ddy=CX[o]-ax_,CY[o]-ay_
                                local rvx,rvy=CVX[o]-avx,CVY[o]-avy
                                if rvx < 0 then rvx=-rvx end
                                if rvy < 0 then rvy=-rvy end
                                local reach=U12+(rvx+rvy)*STEP
                                if ddx<reach and ddx>-reach and ddy<reach and ddy>-reach then
                                    local p,q=a,o; if o<a then p,q=o,a end
                                    local back=contactBack(p,q)
                                    if back then
                                        nc=nc+1
                                        local c=cand[nc]
                                        if c then c[1],c[2],c[3]=p,q,back
                                        else cand[nc]={p,q,back} end
                                    end
                                end
                            end
                        end
                    end
                end
                if nc > 0 then
                    local list=cand
                    if nc > 1 then
                        list={}
                        for i=1,nc do list[i]=cand[i] end
                        table.sort(list,function(x,y)
                            if x[1]~=y[1] then return x[1]<y[1] end
                            return x[2]<y[2]
                        end)
                        table.sort(list,function(a1,a2) return a2[3]<a1[3] end)
                    end
                    for ci=1,nc do
                        local c=list[ci]; local a,b=c[1],c[2]
                        local back,tb=contactBack(a,b)
                        if back then
                            local ct=curT-back; local did=false
                            if back>0 then sample(a,ct); sample(b,ct) end
                            local pdx,pdy=CX[b]-CX[a],CY[b]-CY[a]
                            local dist=sqrt(pdx*pdx+pdy*pdy)
                            local nx,ny
                            if back+1e-9 < tb then
                                local ex=tb-back
                                local qx=pdx-(CVX[b]-CVX[a])*ex
                                local qy=pdy-(CVY[b]-CVY[a])*ex
                                local ql=sqrt(qx*qx+qy*qy)
                                if ql>0 then nx,ny=qx/ql,qy/ql end
                            elseif dist>0 then nx,ny=pdx/dist,pdy/dist end
                            if nx then
                                local rel=(CVX[a]-CVX[b])*nx+(CVY[a]-CVY[b])*ny
                                if rel>0 then
                                    local imp=(1+BALLB)/2*rel
                                    local half=(D-dist)/2; if half<0 then half=0 end
                                    rekey(a,ct,CX[a]-nx*half,CY[a]-ny*half,CVX[a]-imp*nx,CVY[a]-imp*ny,CSX[a],CSY[a],rel)
                                    rekey(b,ct,CX[b]+nx*half,CY[b]+ny*half,CVX[b]+imp*nx,CVY[b]+imp*ny,CSX[b],CSY[b],rel)
                                    if a==0 and first==nil then first=b end
                                    did=true
                                end
                            end
                            if back>0 or did then sample(a,curT); sample(b,curT) end
                        end
                    end
                end
            end

            for i=0,15 do
                if alive[i] and not stopped[i] then
                    sample(i,curT); local x,y=CX[i],CY[i]
                    T0[i]=curT; X0[i]=x; Y0[i]=y
                    VX0[i]=0; VY0[i]=0; AX[i]=0; AY[i]=0; SX0[i]=0; SY0[i]=0
                    TEND[i]=huge; stopped[i]=true
                    CVX[i]=0; CVY[i]=0; CSX[i]=0; CSY[i]=0
                    emit(i,0)
                end
            end

            for _=1,4 do
                local changed=false
                for i13=0,14 do
                    if alive[i13] then
                        for i14=i13+1,15 do
                            if alive[i14] then
                                local ddx,ddy=CX[i14]-CX[i13],CY[i14]-CY[i13]
                                local d2=ddx*ddx+ddy*ddy
                                if d2 < D2-1e-6 and d2 > 0 then
                                    local dist=sqrt(d2); local push=(D-dist)/2+0.0001
                                    local nx,ny=ddx/dist,ddy/dist
                                    CX[i13]=CX[i13]-nx*push; CY[i13]=CY[i13]-ny*push
                                    CX[i14]=CX[i14]+nx*push; CY[i14]=CY[i14]+ny*push
                                    for s=1,2 do
                                        local i=(s==1) and i13 or i14
                                        local x,y=CX[i],CY[i]
                                        if not (HalfY-CM < abs(y)) then
                                            x=math.max(-HalfX+R, math.min(HalfX-R, x))
                                        end
                                        local inMouth=true
                                        if not (HalfX-CM < abs(x)) then inMouth=abs(x)<SM end
                                        if not inMouth then
                                            y=math.max(-HalfY+R, math.min(HalfY-R, y))
                                        end
                                        T0[i]=curT; X0[i]=x; Y0[i]=y
                                        VX0[i]=0; VY0[i]=0; AX[i]=0; AY[i]=0; SX0[i]=0; SY0[i]=0
                                        TEND[i]=huge; stopped[i]=true
                                        CX[i]=x; CY[i]=y; CVX[i]=0; CVY[i]=0; CSX[i]=0; CSY[i]=0
                                        emit(i,0)
                                    end
                                    changed=true
                                end
                            end
                        end
                    end
                end
                if not changed then break end
            end

            local final={}
            for i=0,15 do if alive[i] then final[i]={x=CX[i],y=CY[i]} end end
            return { Keys=keys, Pots=pots, First=first, Final=final, Time=curT }
        end
    end

    local function sameSim(a, b)
        if #a.Pots ~= #b.Pots then return false, "jumlah bola masuk" end
        for i,p in ipairs(a.Pots) do
            local q=b.Pots[i]
            if p.Ball~=q.Ball or p.Pocket~=q.Pocket then return false,"kantong" end
        end
        if a.First ~= b.First then return false,"bola pertama" end
        for id=0,15 do
            local x,y=a.Final[id],b.Final[id]
            if (x==nil) ~= (y==nil) then return false,"bola akhir" end
            if x and (math.abs(x.x-y.x)>1e-5 or math.abs(x.y-y.y)>1e-5) then return false,"posisi akhir" end
        end
        if #a.Keys ~= #b.Keys then return false,"jumlah keyframe" end
        return true
    end

    local function selfCheck()
        local balls = {
            [0]={x=-6.0,y=0.4},[1]={x=-1.5,y=1.1},[2]={x=2.0,y=-2.2},
            [3]={x=4.5,y=0.2},[8]={x=0.5,y=3.0},[9]={x=-3.0,y=-3.0},
            [10]={x=7.0,y=3.5},[11]={x=-8.0,y=-1.0},
        }
        local shots = {
            {DirX=0.93,DirY=0.37,Power=0.55,SpinX=0,SpinY=0},
            {DirX=-0.3,DirY=-0.95,Power=0.9,SpinX=0.3,SpinY=-0.2},
            {DirX=0.6,DirY=-0.8,Power=0.35,SpinX=0,SpinY=0.4},
            {DirX=1,DirY=0.02,Power=1,SpinX=0,SpinY=0},
        }
        for i,sh in ipairs(shots) do
            local okR,ref=pcall(origSimulate,balls,sh)
            local okF,fast=pcall(FastSim.run,balls,sh,nil)
            if not (okR and type(ref)=="table") then return false,"Physics.Simulate error" end
            if not (okF and type(fast)=="table") then return false,"simulasi cepat error" end
            local same,why=sameSim(ref,fast)
            if not same then return false,"tembakan "..i..": "..why end
        end
        return true,"identik"
    end

    local ok, a, b = pcall(selfCheck)
    if ok then FAST_OK, _FAST_WHY = a, b else FAST_OK, _FAST_WHY = false, tostring(a) end

    -- Helper functions
    getBallGroup = function(id)
        if id==0 then return "Cue" end
        if id==8 then return "Eight" end
        if id>=1 and id<=7 then return "Solid" end
        if id>=9 and id<=15 then return "Stripe" end
        return "Unknown"
    end

    t2w = function(view, tx, ty)
        local ok2,cf=pcall(view.ToWorld,view,tx,ty)
        if ok2 and cf then
            if typeof(cf)=="Vector3" then return cf+Vector3.new(0,0.5,0) end
            return cf.Position+Vector3.new(0,0.5,0)
        end
        return Vector3.new(tx,0.8,ty)
    end

    parseFlatBalls = function(flat)
        if type(flat)~="table" then return nil,nil,0 end
        local out,ids,count={},{},0
        for i=1,#flat,3 do
            local id,x,y=flat[i],flat[i+1],flat[i+2]
            if type(id)=="number" and type(x)=="number" and type(y)=="number" then
                out[id]={x=x,y=y}; ids[id]=true; count=count+1
            end
        end
        return out,ids,count
    end

    isPlayerInGame = function(players)
        if type(players)~="table" then return false end
        for _,p in ipairs(players) do
            if type(p)=="table" and p.UserId==LocalPlayer.UserId then return true
            elseif type(p)=="number" and p==LocalPlayer.UserId then return true end
        end
        return false
    end

    readXY = function(b)
        if type(b)~="table" then return nil end
        local x,y = b.x or b.X, b.y or b.Y
        if type(x)=="number" and type(y)=="number" then return x,y end
        return nil
    end

    looksLikeBalls = function(t)
        if type(t)~="table" then return false end
        local n=0
        for k,b in pairs(t) do
            if type(k)=="number" and k>=0 and k<=15 and readXY(b) then
                n=n+1; if n>=2 then return true end
            end
        end
        return false
    end

    extractBalls = function(state)
        if type(state)~="table" then return nil end
        local b = state.balls or state.Balls or state.Bola
        if looksLikeBalls(b) then return b end
        if looksLikeBalls(state) then return state end
        return nil
    end

    isBallActiveFlag = function(b)
        if type(b)~="table" then return false end
        if b.potted==true or b.inPocket==true or b.removed==true then return false end
        if b.alive==false or b.active==false or b.visible==false or b.onTable==false then return false end
        return true
    end

    isConsistent = function(src, cueX, cueY)
        if not src or not cueX or not cueY then return false end
        local cx,cy = readXY(src[0])
        if not cx then return false end
        local dx,dy = cx-cueX, cy-cueY
        return dx*dx+dy*dy < T.CUE_CONSISTENCY_R * T.CUE_CONSISTENCY_R
    end

    findInView = function(view)
        local best,bestScore=nil,0
        local seen={}
        local function scan(t,depth)
            if seen[t] or depth>2 then return end
            seen[t]=true
            if depth>0 and looksLikeBalls(t) then
                local score=0
                for _ in pairs(t) do score=score+1 end
                if t[0] then score=score+5 end
                if score>bestScore then best,bestScore=t,score end
            end
            for _,v in pairs(t) do
                if type(v)=="table" and not seen[v] then scan(v,depth+1) end
            end
        end
        pcall(scan,view,0)
        return best
    end

    currentBallSource = function(view, cueX, cueY, now)
        if LIVE.balls and LIVE.activeIds then
            return LIVE.balls, "table-update", true, LIVE.activeIds
        end
        if CACHE.capturedBalls and isConsistent(CACHE.capturedBalls, cueX, cueY) then
            return CACHE.capturedBalls, "predict-hook", true, nil
        end
        local st = CACHE.byView[view]
        if st and isConsistent(st, cueX, cueY) then
            return st, "state-per-view", true, nil
        end
        if now - (CACHE.lastScan[view] or 0) > 1 then
            CACHE.lastScan[view] = now
            CACHE.scanned[view] = findInView(view)
        end
        local sc = CACHE.scanned[view]
        if sc and isConsistent(sc, cueX, cueY) then
            return sc, "view-scan", true, nil
        end
        return nil, "inconsistent", false, nil
    end

    snapshot = function(src, cueX, cueY, pred, activeIds)
        local map={}
        if src then
            for k,b in pairs(src) do
                if type(k)=="number" and k>=1 and k<=15 then
                    local ok3=true
                    if activeIds then
                        if not activeIds[k] then ok3=false end
                    else
                        if not isBallActiveFlag(b) then ok3=false end
                    end
                    if ok3 then
                        local x,y=readXY(b)
                        if x then map[k]={x=x,y=y} end
                    end
                end
            end
        end
        map[0] = { x=cueX, y=cueY }
        if type(pred)=="table" and pred.Ball and not map[pred.Ball] then
            local px = pred.X or pred.x
            local py = pred.Y or pred.y
            local ox = pred.ObjectX or pred.objectX
            local oy = pred.ObjectY or pred.objectY
            if type(px)=="number" and type(py)=="number" and type(ox)=="number" and type(oy)=="number" then
                map[pred.Ball] = { x=px+ox*Radius*2, y=py+oy*Radius*2 }
            end
        end
        return map
    end

    -- DETEKSI
    local S  = BilliardConfig.Strings or {}
    local GC = BilliardConfig.Gui or {}
    local SG = S.Groups or {}

    up = function(x) return string.upper(tostring(x or "")) end
    local W_SOLID  = up(SG.Solid  or "PENUH")
    local W_STRIPE = up(SG.Stripe or "BELANG")

    groupOfWord = function(u)
        if u:find(W_SOLID,1,true) then return "Solid" end
        if u:find(W_STRIPE,1,true) then return "Stripe" end
        return nil
    end

    otherGroup = function(g)
        if g=="Solid" then return "Stripe" end
        if g=="Stripe" then return "Solid" end
        return nil
    end

    fmtToPattern = function(fmt)
        local out,i={},1
        while i<=#fmt do
            local two=fmt:sub(i,i+1)
            if two=="%s" then out[#out+1]="(.-)"; i=i+2
            elseif two=="%d" then out[#out+1]="(%d+)"; i=i+2
            else
                local ch=string.upper(fmt:sub(i,i))
                if ch:find("[%^%$%(%)%.%[%]%*%+%-%?%%]") then ch="%"+ch end
                out[#out+1]=ch; i=i+1
            end
        end
        return "^"..table.concat(out).."$"
    end

    local P_ASSIGNED = fmtToPattern(S.Assigned or "%s dapat bola %s")
    local P_TARGET   = fmtToPattern(S.TargetBall or "TARGET: BOLA %d")
    local W_MODE8    = up(S.Mode or "8-BALL")
    local W_MODE9    = up(S.Mode9 or "9-BALL")

    local myNames={}
    do
        local n1,n2=up(LocalPlayer.DisplayName), up(LocalPlayer.Name)
        if #n1>=2 then myNames[#myNames+1]=n1 end
        if #n2>=2 and n2~=n1 then myNames[#myNames+1]=n2 end
    end

    isMine = function(u)
        for _,n in ipairs(myNames) do
            if u:find(n,1,true) then return true end
        end
        return false
    end

    guiRoot = function()
        local pg=LocalPlayer:FindFirstChildOfClass("PlayerGui")
        if not pg then return nil end
        local sg=pg:FindFirstChild(GC.ScreenGui or "MiniGames")
        return sg and sg:FindFirstChild(GC.Root or "Billiard")
    end

    visibleTexts = function(root)
        local out={}
        for _,o in ipairs(root:GetDescendants()) do
            if o:IsA("TextLabel") or o:IsA("TextButton") then
                local t=o.Text
                if type(t)=="string" and t~="" then
                    local vis,cur=true,o
                    while cur and cur~=root do
                        if cur:IsA("GuiObject") and not cur.Visible then vis=false; break end
                        cur=cur.Parent
                    end
                    if vis then out[#out+1]={o=o, up=up(t), raw=t} end
                end
            end
        end
        return out
    end

    cardGroup = function(entry, root)
        local A=entry.o.Parent
        for _=1,4 do
            if not A or A==root then return nil end
            local found,n=nil,0
            local seen={}
            for _,d in ipairs(A:GetDescendants()) do
                if d:IsA("TextLabel") or d:IsA("TextButton") then
                    local g=groupOfWord(up(d.Text))
                    if g and not seen[g] then seen[g]=true; found=g; n=n+1 end
                end
            end
            if n==1 then return found end
            if n>=2 then return nil end
            A=A.Parent
        end
        return nil
    end

    scanGui = function()
        local root=guiRoot()
        if not root then return nil end
        local res={}
        local texts=visibleTexts(root)
        local h8,h9=false,false
        local pro=false
        for _,t in ipairs(texts) do
            if t.up:find(W_MODE9,1,true) or t.up:match(P_TARGET) then h9=true end
            if t.up:find(W_MODE8,1,true) then h8=true end
            if t.up:find(" PRO",1,true) then pro=true end
            local who,what=t.up:match(P_ASSIGNED)
            if who and what then
                local g=groupOfWord(what)
                if g then res.group = isMine(who) and g or otherGroup(g) end
            end
        end
        if h9 and not h8 then res.mode=9 elseif h8 and not h9 then res.mode=8 end
        if pro then res.pro=true end
        if not res.group and #myNames>0 then
            local top=root:FindFirstChild(GC.Top or "Top")
            local cards=top and visibleTexts(top) or texts
            local cardRoot=top or root
            for _,t in ipairs(cards) do
                if isMine(t.up) and not t.up:match(P_ASSIGNED) then
                    local g=cardGroup(t,cardRoot)
                    if g then res.group=g; break end
                end
            end
        end
        return res
    end

    isProMode = function()
        local ll=LIVE.level
        if ll==true or ll==1 then return true end
        if type(ll)=="string" and string.lower(ll):find("pro") then return true end
        if DET.guiPro then return true end
        return false
    end

    updateRules = function(src)
        local set,count,maxId={},0,0
        for id=1,15 do
            local b=src and src[id]
            if b and readXY(b) and isBallActiveFlag(b) then
                set[id]=true; count=count+1; maxId=id
            end
        end
        local all9=true
        for id=1,9 do if not set[id] then all9=false end end

        if count==15 and DET.prevCount~=15 then
            DET.guiGroup, DET.guiMode, DET.inferMode = nil, nil, 8
        elseif count==9 and maxId==9 and all9 and DET.prevCount~=9 then
            DET.guiGroup, DET.guiMode, DET.inferMode = nil, nil, 9
        end
        if maxId>=10 then DET.inferMode=8
        elseif DET.inferMode==nil and set[9] then DET.inferMode=9 end
        DET.prevCount=count

        local g=scanGui()
        if g then
            if g.mode then DET.guiMode=g.mode end
            if g.group then DET.guiGroup=g.group end
            if g.pro~=nil then DET.guiPro=g.pro end
        end

        local mode,msrc
        if DET.manualMode then mode,msrc=DET.manualMode,"manual"
        elseif LIVE.mode then
            local lm=nil
            local ml=string.lower(tostring(LIVE.mode))
            if ml:find("nine") or ml:find("9") then lm=9
            elseif ml:find("eight") or ml:find("8") then lm=8 end
            if lm then mode,msrc=lm,"table-update" end
        end
        if not mode then
            if DET.guiMode then mode,msrc=DET.guiMode,"gui"
            elseif DET.inferMode then mode,msrc=DET.inferMode,"bola"
            else mode,msrc=8,"default" end
        end

        local group,gsrc="Open","default"
        if mode==8 then
            if DET.manualGroup then group,gsrc=DET.manualGroup,"manual"
            elseif DET.guiGroup then group,gsrc=DET.guiGroup,"gui" end
        end

        DET.R.mode, DET.R.modeSrc, DET.R.group, DET.R.groupSrc = mode,msrc,group,gsrc
        DET.R.set, DET.R.count = set,count
        DET.R.key = mode.."|"..group
    end

    makeCtx = function(map)
        local set,count={},0
        for id=1,15 do if map[id] then set[id]=true; count=count+1 end end
        return { mode=DET.R.mode, group=DET.R.group, set=set, count=count, target=LIVE.target }
    end

    makeLegal = function(ctx)
        local isBreak=(ctx.mode==8 and ctx.count>=15) or (ctx.mode==9 and ctx.count>=9)
        local low
        if ctx.mode==9 then
            for id=1,15 do if ctx.set[id] then low=id; break end end
        end
        local remaining=0
        if ctx.mode==8 and ctx.group~="Open" then
            for id=1,15 do
                if ctx.set[id] and getBallGroup(id)==ctx.group then remaining=remaining+1 end
            end
        end
        return function(id)
            if isBreak then return C.TARGET end
            if ctx.mode==9 then
                local tgt=(type(ctx.target)=="number") and ctx.target or low
                return (id==tgt) and C.TARGET or C.BAD
            end
            local g=getBallGroup(id)
            if ctx.group=="Open" then
                local others=0
                for k=1,15 do if ctx.set[k] and k~=8 then others=others+1 end end
                if others==0 then return (g=="Eight") and C.TARGET or C.BAD end
                return (g~="Eight") and C.TARGET or C.BAD
            end
            local target=(remaining>0) and ctx.group or "Eight"
            return (g==target) and C.TARGET or C.BAD
        end
    end

    hudText = function()
        local head=(DET.R.mode==9) and "9-BALL" or "8-BALL"
        if isProMode() then head=head.." PRO" end
        local body
        if DET.R.mode==9 then
            local low
            for id=1,15 do if DET.R.set[id] then low=id; break end end
            local tgt=(type(LIVE.target)=="number") and LIVE.target or low
            body=tgt and ("TARGET: BOLA "..tgt) or "-"
        elseif DET.R.group=="Solid" then body="KECIL / "..W_SOLID.." (1-7)"
        elseif DET.R.group=="Stripe" then body="BESAR / "..W_STRIPE.." (9-15)"
        else body=up(SG.Open or "MEJA BEBAS") end
        local pw=string.format("PWR %d%%%s", math.floor(PWR.curPower*100+0.5),
            (PWR.curPowerSrc=="live" or PWR.curPowerSrc=="manual") and "" or "*")
        return head.."  -  "..body.."  -  "..pw
    end

    -- HUD
    if T.SHOW_HUD then
        pcall(function()
            GUI_HUD.hudGui=Instance.new("ScreenGui")
            GUI_HUD.hudGui.Name="_zh"; GUI_HUD.hudGui.ResetOnSpawn=false; GUI_HUD.hudGui.DisplayOrder=999998
            GUI_HUD.hudGui.Enabled=true
            GUI_HUD.hudGui.Parent=PG
            GUI_HUD.hudLabel=Instance.new("TextLabel")
            GUI_HUD.hudLabel.AnchorPoint=Vector2.new(0.5,0)
            GUI_HUD.hudLabel.Position=UDim2.new(0.5,0,0,IS_MOBILE and 66 or 52)
            GUI_HUD.hudLabel.Size=UDim2.new(0,IS_MOBILE and 280 or 410,0,IS_MOBILE and 20 or 22)
            GUI_HUD.hudLabel.BackgroundColor3=Color3.fromRGB(0,0,0)
            GUI_HUD.hudLabel.BackgroundTransparency=0.45
            GUI_HUD.hudLabel.TextColor3=Color3.fromRGB(255,255,255)
            GUI_HUD.hudLabel.TextSize=IS_MOBILE and 11 or 14
            GUI_HUD.hudLabel.TextStrokeTransparency=0.6
            GUI_HUD.hudLabel.Visible=false
            GUI_HUD.hudLabel.Parent=GUI_HUD.hudGui
        end)
    end

    setHud = function(visible)
        if not GUI_HUD.hudLabel then return end
        if visible then
            local t=hudText()
            if t~=GUI_HUD.hudLast then GUI_HUD.hudLast=t; GUI_HUD.hudLabel.Text=t end
        end
        if visible~=GUI_HUD.hudShown then GUI_HUD.hudShown=visible; GUI_HUD.hudLabel.Visible=visible end
    end

    -- BEAM
    BEAM.folder=Instance.new("Folder")
    BEAM.folder.Name="_zf"; BEAM.folder.Parent=workspace.Terrain

    for i=1,BEAM.MAX_SEGS do
        local a0=Instance.new("Attachment"); a0.Parent=workspace.Terrain
        local a1=Instance.new("Attachment"); a1.Parent=workspace.Terrain
        local b=Instance.new("Beam")
        b.Attachment0=a0; b.Attachment1=a1
        b.FaceCamera=true; b.Segments=1
        b.CurveSize0=0; b.CurveSize1=0
        b.LightEmission=0; b.LightInfluence=0; b.ZOffset=0
        b.TextureLength=999; b.Enabled=false
        b.Parent=workspace.Terrain
        BEAM.segs[i]={a0=a0,a1=a1,beam=b}
    end

    for i=1,BEAM.MAX_DOTS do
        local p=Instance.new("Part")
        p.Size=Vector3.new(0.1,0.1,0.1); p.Shape=Enum.PartType.Ball
        p.Material=Enum.Material.Neon
        p.Anchored=true; p.CanCollide=false; p.CastShadow=false
        p.Transparency=1; p.Parent=BEAM.folder
        BEAM.dots[i]=p
    end

    for i,pk in ipairs(Pockets) do
        local part=Instance.new("Part")
        part.Shape=Enum.PartType.Ball; part.Material=Enum.Material.Neon
        part.Anchored=true; part.CanCollide=false; part.CastShadow=false
        part.Size=Vector3.new(pk[3]*2,pk[3]*2,pk[3]*2)
        part.Color=C.RING; part.Transparency=1
        part.Position=Vector3.new(pk[1],0.8,pk[2])
        part.Parent=BEAM.folder
        BEAM.pocketParts[i]=part
        BEAM.pocketState[i]={color=C.RING, pendingColor=nil, pendingSince=0}
    end

    updatePocketRings = function(view, activeColors, now)
        for i,pk in ipairs(Pockets) do
            local part=BEAM.pocketParts[i]
            local state=BEAM.pocketState[i]
            if part and state then
                local newColor=(activeColors and activeColors[i]) or C.RING
                local ok4,wp=pcall(t2w,view,pk[1],pk[2])
                if ok4 and wp then part.Position=wp end
                if newColor~=state.color then
                    if state.pendingColor~=newColor then
                        state.pendingColor=newColor; state.pendingSince=now
                    elseif now-state.pendingSince>=T.POCKET_COMMIT_DELAY then
                        state.color=newColor; state.pendingColor=nil; part.Color=newColor
                    end
                else state.pendingColor=nil end
                part.Transparency=(state.color==C.RING) and 0.45 or 0.25
            end
        end
    end

    hideAll = function()
        for i=1,BEAM.MAX_SEGS do BEAM.segs[i].beam.Enabled=false end
        for i=1,BEAM.MAX_DOTS do BEAM.dots[i].Transparency=1 end
        for _,part in ipairs(BEAM.pocketParts) do if part then part.Transparency=1 end end
        BEAM.si, BEAM.di, BEAM.prevSi, BEAM.prevDi = 0,0,0,0
    end

    beginFrame = function()
        BEAM.prevSi=math.min(BEAM.si,BEAM.MAX_SEGS)
        BEAM.prevDi=math.min(BEAM.di,BEAM.MAX_DOTS)
        BEAM.si,BEAM.di=0,0
    end

    endFrame = function()
        local usedS,usedD=math.min(BEAM.si,BEAM.MAX_SEGS), math.min(BEAM.di,BEAM.MAX_DOTS)
        for i=usedS+1,BEAM.prevSi do BEAM.segs[i].beam.Enabled=false end
        for i=usedD+1,BEAM.prevDi do BEAM.dots[i].Transparency=1 end
    end

    useSeg = function(wp1, wp2, color, alpha, width)
        BEAM.si=BEAM.si+1
        if BEAM.si>BEAM.MAX_SEGS then return end
        if (wp1-wp2).Magnitude < 0.05 then BEAM.si=BEAM.si-1; return end
        local s=BEAM.segs[BEAM.si]
        s.a0.WorldPosition=wp1; s.a1.WorldPosition=wp2
        s.beam.Color=ColorSequence.new(color)
        s.beam.Transparency=NumberSequence.new(alpha)
        s.beam.Width0=math.max(0.1,width); s.beam.Width1=math.max(0.1,width)
        s.beam.Enabled=true
    end

    useDot = function(wp, color, size, alpha)
        BEAM.di=BEAM.di+1
        if BEAM.di>BEAM.MAX_DOTS then return end
        local d=BEAM.dots[BEAM.di]
        local s=math.max(0.15,size)
        d.Size=Vector3.new(s,s,s); d.Color=color
        d.Transparency=alpha or 0.1; d.Position=wp
    end

    keyPos = function(k, t)
        local dt=t-k[1]; if dt<0 then dt=0 end
        local vx,vy,ax,ay=k[4],k[5],k[6],k[7]
        if ax==0 and ay==0 then
            local sp=math.sqrt(vx*vx+vy*vy)
            if sp<=0 then return k[2],k[3] end
            local tstop=math.log((sp+u146)/u146)/RollDrag
            if dt>tstop then dt=tstop end
            local d=(sp+u146)*(1-math.exp(-RollDrag*dt))/RollDrag - u146*dt
            return k[2]+vx/sp*d, k[3]+vy/sp*d
        end
        return k[2]+vx*dt+0.5*ax*dt*dt, k[3]+vy*dt+0.5*ay*dt*dt
    end

    addSegments = function(out, k, tEnd, endX, endY, color, alpha, width)
        local dur=tEnd-k[1]; local n=1
        if not (k[6]==0 and k[7]==0) and dur>0.04 then n=T.SLIDE_SAMPLES end
        local px,py=k[2],k[3]
        for s=1,n do
            local x,y
            if s==n and endX then x,y=endX,endY
            else x,y=keyPos(k, k[1]+dur*s/n) end
            local dx,dy=x-px,y-py
            if dx*dx+dy*dy>0.0016 then
                out[#out+1]={px,py,x,y,color,alpha,width}
                px,py=x,y
            end
        end
        return px,py
    end

    buildDraw = function(res, ctx, truncated)
        local D={segs={},dots={},pockets={}}
        local outS,outD=D.segs,D.dots
        local keys=res.Keys or {}
        local legal=makeLegal(ctx)

        local tracks,order={},0
        for i=1,#keys,11 do
            local id=keys[i]; order=order+1
            local list=tracks[id]
            if not list then list={}; tracks[id]=list end
            list[#list+1]={
                keys[i+1],keys[i+2],keys[i+3],keys[i+4],keys[i+5],
                keys[i+6],keys[i+7],keys[i+8],keys[i+9],keys[i+10],order,
            }
        end

        local firstId=res.First
        local firstColor=firstId and legal(firstId) or C.TARGET
        local isIllegal=(firstId~=nil and firstColor==C.BAD)

        local potT={}
        for _,p in ipairs(res.Pots or {}) do
            if potT[p.Ball]==nil then
                potT[p.Ball]=p.T
                if not isIllegal and p.Ball~=0 then D.pockets[p.Pocket]=C.RING_A end
            end
        end
        if not isIllegal then
            for _,p in ipairs(res.Pots or {}) do
                if p.Ball==0 then D.pockets[p.Pocket]=C.BAD end
            end
        end

        local ids={}
        for id in pairs(tracks) do ids[#ids+1]=id end
        table.sort(ids)

        for _,id in ipairs(ids) do
            if not (isIllegal and id~=0) then
                local list=tracks[id]
                table.sort(list,function(a,b)
                    if a[1]~=b[1] then return a[1]<b[1] end
                    return a[11]<b[11]
                end)
                local bounces,hitBall,moved=0,false,false
                local tPot=potT[id]
                local lastX,lastY=list[1][2],list[1][3]

                if not isIllegal and id==firstId then
                    outD[#outD+1]={list[1][2],list[1][3],firstColor,0.85,0.6}
                end
                for i=1,#list do
                    local k=list[i]; local imp=k[10]
                    if imp<0 then bounces=bounces+1
                    elseif imp>0 and id==0 and not hitBall then
                        hitBall=true
                        outD[#outD+1]={k[2],k[3],isIllegal and C.BAD or C.CUE,Radius*2,0.5}
                        if isIllegal then break end
                    end
                    if bounces>T.MAX_RAIL_BOUNCES then break end

                    local color,width
                    if id==0 then
                        if isIllegal then color,width=C.BAD,C.W_MAIN
                        elseif hitBall then color,width=C.AFTER,C.W_AFTER
                        else color,width=C.CUE,C.W_MAIN end
                    elseif id==firstId then color,width=firstColor,C.W_OBJ
                    else color,width=C.OBJ,C.W_OBJ end
                    local alpha=math.min(0.7,0.05+bounces*0.13)
                    width=width*math.max(0.45,1-bounces*0.12)

                    if imp<0 then
                        outD[#outD+1]={k[2],k[3],color,math.max(0.14,width*1.4),alpha+0.1}
                    end

                    local nextK=list[i+1]
                    local tEnd=nextK and nextK[1] or nil
                    if tPot and (not tEnd or tEnd>tPot) then tEnd=tPot end
                    if tEnd and tEnd>k[1] then
                        local ex,ey
                        if nextK and tEnd==nextK[1] then ex,ey=nextK[2],nextK[3] end
                        lastX,lastY=addSegments(outS,k,tEnd,ex,ey,color,alpha,width)
                        moved=true
                    end
                end
                if moved and not tPot and not isIllegal then
                    local f=res.Final and res.Final[id]
                    local ex=(f and f.x) or lastX
                    local ey=(f and f.y) or lastY
                    local fade=truncated and 0.2 or 0
                    if id==0 then
                        outD[#outD+1]={ex,ey,C.CUE,Radius*2,0.55+fade}
                    else
                        outD[#outD+1]={ex,ey,(id==firstId) and firstColor or C.OBJ,0.3,0.25+fade}
                    end
                end
            end
        end
        return D
    end

    drawPaths = function(view, D)
        for i=1,#D.segs do
            local s=D.segs[i]
            useSeg(t2w(view,s[1],s[2]), t2w(view,s[3],s[4]), s[5],s[6],s[7])
        end
        for i=1,#D.dots do
            local d=D.dots[i]
            useDot(t2w(view,d[1],d[2]), d[3],d[4],d[5])
        end
    end

    drawQuick = function(view, d)
        local p=d.pred
        local ex=(type(p)=="table" and (p.X or p.x)) or d.cueX
        local ey=(type(p)=="table" and (p.Y or p.y)) or d.cueY
        useSeg(t2w(view,d.cueX,d.cueY), t2w(view,ex,ey), C.CUE, 0.05, C.W_MAIN)
        useDot(t2w(view,ex,ey), C.CUE, 0.3, 0.3)
    end

    findPowerLabel = function()
        local root=guiRoot()
        if not root then return nil end
        local pname=GC.Power or "Power"
        local best,bestScore=nil,0
        for _,o in ipairs(root:GetDescendants()) do
            if o:IsA("TextLabel") or o:IsA("TextButton") then
                local t=o.Text
                if type(t)=="string" and t:match("^%s*%d+%s*%%%s*$") then
                    local score=1; local cur=o
                    while cur and cur~=root do
                        if cur.Name==pname then score=2; break end
                        cur=cur.Parent
                    end
                    if score>bestScore then best,bestScore=o,score end
                end
            end
        end
        return best
    end

    updatePower = function(now)
        if (not PWR.label or not PWR.label.Parent) and now-PWR.lastFind>1 then
            PWR.lastFind=now; PWR.label=findPowerLabel()
        end
        if not PWR.label then return end
        local ok5,txt=pcall(function() return PWR.label.Text end)
        local pct=ok5 and tonumber(string.match(tostring(txt),"(%d+)")) or nil
        if not pct then return end
        if pct>0 then
            PWR.livePct=pct
            if pct>PWR.peakPct then PWR.peakPct=pct end
        else
            if PWR.peakPct>0 then PWR.lastShotPower=PWR.peakPct/100; PWR.peakPct=0 end
            PWR.livePct=0
            for i=1,T.POWER_SMOOTH_WINDOW do PWR.history[i]=0 end
            PWR.histIdx=1
        end
    end

    effectivePower = function()
        if PWR.manualPower then return PWR.manualPower,"manual" end
        if PWR.livePct>0 then
            PWR.history[PWR.histIdx]=PWR.livePct
            PWR.histIdx=(PWR.histIdx % T.POWER_SMOOTH_WINDOW)+1
            local sum,n=0,0
            for i=1,T.POWER_SMOOTH_WINDOW do
                if PWR.history[i] and PWR.history[i]>0 then sum=sum+PWR.history[i]; n=n+1 end
            end
            local avg=(n>0) and (sum/n) or PWR.livePct
            return avg/100,"live"
        end
        if PWR.lastShotPower and PWR.lastShotPower>=T.MIN_FALLBACK_POWER then
            return PWR.lastShotPower,"tembakan terakhir"
        end
        return math.max(T.ASSUMED_POWER,T.MIN_FALLBACK_POWER),"tebakan"
    end

    simulate = function(map, dx, dy, power)
        if FAST_OK then
            local t0=os.clock()
            local ok6,res=pcall(FastSim.run, map,
                {DirX=dx,DirY=dy,Power=power,SpinX=T.SPIN_X,SpinY=T.SPIN_Y}, T.LINE_SECONDS)
            return ok6,res,os.clock()-t0,T.LINE_SECONDS
        end
        local ok6,res,took=runSync(map,dx,dy,SIM.rtHorizon,power)
        return ok6,res,took,SIM.rtHorizon
    end

    computeSig = function(d, src, power, activeIds)
        local p=d.pred
        local px=(type(p)=="table" and (p.X or p.x)) or nil
        local py=(type(p)=="table" and (p.Y or p.y)) or nil
        if type(px)~="number" or type(py)~="number" then return nil end
        local dx,dy=px-d.cueX, py-d.cueY
        local l=math.sqrt(dx*dx+dy*dy)
        if l<1e-4 then return nil end
        dx,dy=dx/l,dy/l
        local h=0
        if src then
            for id,b in pairs(src) do
                if type(id)=="number" and id>=1 and id<=15 then
                    if (not activeIds) or activeIds[id] then
                        local x,y=readXY(b)
                        if x then h=h+(id+1)*(x*12.9898+y*78.233) end
                    end
                end
            end
        end
        local sig=string.format("%.3f|%.3f|%.2f|%.2f|%.1f|%.2f|%.2f|%.2f|%s",
            dx,dy,d.cueX,d.cueY,h,power,T.SPIN_X,T.SPIN_Y,DET.R.key)
        return sig,dx,dy
    end

    visualSame = function(a, b)
        if not a or not b then return false end
        if #a.segs~=#b.segs or #a.dots~=#b.dots then return false end
        for i=1,#a.segs do
            local sa,sb=a.segs[i],b.segs[i]
            if math.abs(sa[1]-sb[1])>T.BEAM_POS_TOLERANCE
               or math.abs(sa[2]-sb[2])>T.BEAM_POS_TOLERANCE
               or math.abs(sa[3]-sb[3])>T.BEAM_POS_TOLERANCE
               or math.abs(sa[4]-sb[4])>T.BEAM_POS_TOLERANCE then return false end
            if sa[5]~=sb[5] then return false end
            if math.abs((sa[6] or 0)-(sb[6] or 0))>0.05 then return false end
            if math.abs((sa[7] or 0)-(sb[7] or 0))>0.02 then return false end
        end
        for i=1,#a.dots do
            local da,db=a.dots[i],b.dots[i]
            if math.abs(da[1]-db[1])>T.BEAM_POS_TOLERANCE
               or math.abs(da[2]-db[2])>T.BEAM_POS_TOLERANCE
               or da[3]~=db[3] then return false end
        end
        return true
    end

    -- HOOKS
    origShow = TableView.ShowGuide
    origHide = TableView.HideGuide

    getBallsForPredict = function(self)
        if LIVE.balls then return LIVE.balls end
        if CACHE.capturedBalls then return CACHE.capturedBalls end
        local st=self and CACHE.byView[self]
        if st then return st end
        local sc=self and CACHE.scanned[self]
        if sc then return sc end
        return nil
    end

    applyGuideData = function(self, cueX, cueY, pred, myTurn, bad)
        if not (ST.active and myTurn and pred) then
            if ST.active and ST.lastData and ST.lastData.view==self then
                ST.offSince=ST.offSince or os.clock()
            end
            return false
        end
        local viewChanged=(ST.lastData~=nil) and (ST.lastData.view~=self)
        local prev=ST.lastData
        if not prev or prev.view~=self or (prev.cueX-cueX)^2+(prev.cueY-cueY)^2 > 1e-4 then
            ST.cueMatched, ST.mismatchSince = false, nil
        end
        ST.lastData={view=self,cueX=cueX,cueY=cueY,pred=pred}
        ST.guideOn=true; ST.offSince=nil; ST.needNativeHide=true
        if viewChanged then
            CACHE.capturedBalls=nil; CACHE.capturedPrimary=false
            CACHE.byView={}; CACHE.scanned={}; CACHE.lastScan={}
            LIVE.balls=nil; LIVE.activeIds=nil
            SIM.good, SIM.goodSig, SIM.drawnD, ST.curSig, ST.failSig = nil,nil,nil,nil,nil
        end
        if ST.update then pcall(ST.update, os.clock()) end
        return true
    end

    captureGuideCall = function(self, ...)
        ST.lastView=self
        local n=select("#",...)
        if n<3 then return false end
        local a1,a2,a3,a4,a5=...
        local cueX,cueY,pred,myTurn,bad
        if type(a1)=="number" and type(a2)=="number" then
            cueX,cueY=a1,a2
            if type(a3)=="table" then
                local px=a3.X or a3.x; local py=a3.Y or a3.y
                if type(px)=="number" and type(py)=="number" then
                    pred=a3
                    if n>=5 then myTurn=a4; bad=a5
                    elseif n==4 then
                        if type(a4)=="boolean" then myTurn=a4 else myTurn=true; bad=a4 end
                    else myTurn=true end
                    if myTurn==nil then myTurn=true end
                else
                    local dx=a3.DirX or a3.dx; local dy=a3.DirY or a3.dy
                    if type(dx)=="number" and type(dy)=="number" then
                        myTurn=a4; if myTurn==nil then myTurn=true end
                        local balls=getBallsForPredict(self)
                        if balls then
                            local ok7,p=pcall(Physics.Predict,balls,cueX,cueY,dx,dy)
                            if ok7 and type(p)=="table" then pred=p end
                        end
                        if not pred then pred={X=cueX+dx*8,Y=cueY+dy*8} end
                    end
                end
            elseif type(a3)=="number" and type(a4)=="number" then
                local dx,dy=a3,a4
                myTurn=a5; if myTurn==nil then myTurn=true end
                local balls=getBallsForPredict(self)
                if balls then
                    local ok7,p=pcall(Physics.Predict,balls,cueX,cueY,dx,dy)
                    if ok7 and type(p)=="table" then pred=p end
                end
                if not pred then
                    local len=math.sqrt(dx*dx+dy*dy)
                    if len>1e-6 then dx,dy=dx/len,dy/len end
                    pred={X=cueX+dx*8,Y=cueY+dy*8}
                end
            end
        end
        if cueX and cueY and pred then
            return applyGuideData(self,cueX,cueY,pred,myTurn,bad)
        end
        return false
    end

    TableView.ShowGuide=function(self, ...)
        local okR,r=pcall(origShow,self,...)
        if not okR then r=nil end
        pcall(function() captureGuideCall(self,...) end)
        return r
    end

    for _,name in ipairs({
        "ShowCueGuide","ShowCueLine","ShowProGuide","ShowAim","ShowAimLine",
        "ShowGuideLine","ShowLine","ShowPath","ShowPrediction","DrawGuide",
        "DrawLine","UpdateGuide","UpdateLine","RenderGuide","RenderLine",
        "SetGuide","SetAim","Aim",
    }) do
        local f=TableView[name]
        if type(f)=="function" and name~="ShowGuide" then
            local ok8=pcall(function()
                TableView[name]=function(self, ...)
                    local okR,r=pcall(f,self,...)
                    pcall(function() captureGuideCall(self,...) end)
                    return r
                end
            end)
            if ok8 then hookedView[name]=f end
        end
    end

    TableView.HideGuide=function(self, ...)
        if not ST.active then
            local ok9,r=pcall(origHide,self,...)
            return r
        end
        pcall(function()
            if ST.lastData and ST.lastData.view==self then
                ST.offSince=ST.offSince or os.clock()
            end
        end)
        return
    end

    for _,name in ipairs({
        "HideCueGuide","HideCueLine","HideProGuide","HideAim","HideLine",
        "HidePath","HidePrediction","ClearGuide","ClearAim","HideGuideLine",
    }) do
        local f=TableView[name]
        if type(f)=="function" then
            local ok10=pcall(function()
                TableView[name]=function(self, ...)
                    local okR,r=pcall(f,self,...)
                    pcall(function()
                        if ST.lastData and ST.lastData.view==self then
                            ST.offSince=ST.offSince or os.clock()
                        end
                    end)
                    return r
                end
            end)
            if ok10 then hookedView[name]=f end
        end
    end

    -- HOOK Physics.Predict & Simulate
    for _,name in ipairs({"Predict","IsFree","NearestFree","FreeSpot"}) do
        local f = Physics[name]
        if type(f)=="function" then
            local primary = (name=="Predict")
            local ok11 = pcall(function()
                Physics[name] = function(balls, ...)
                    if primary then
                        local args={...}
                        local res = f(balls, ...)
                        if type(balls)=="table" and looksLikeBalls(balls) then
                            if balls ~= CACHE.capturedBalls or not CACHE.capturedPrimary then
                                CACHE.capturedBalls = balls
                                CACHE.capturedPrimary = true
                            end
                            ST.lastPredict = {
                                balls=balls, cueX=args[1], cueY=args[2],
                                dx=args[3], dy=args[4], pred=res, time=os.clock(),
                            }
                        end
                        return res
                    end
                    if type(balls)=="table" and balls ~= CACHE.capturedBalls
                        and (primary or not CACHE.capturedPrimary) and looksLikeBalls(balls) then
                        CACHE.capturedBalls = balls
                        if primary then CACHE.capturedPrimary = true end
                    end
                    return f(balls, ...)
                end
            end)
            if ok11 then hookedPhysics[name] = f end
        end
    end

    do
        local f = Physics.Simulate
        if type(f)=="function" and f == origSimulate then
            local ok12 = pcall(function()
                Physics.Simulate = function(balls, params, ...)
                    local res = f(balls, params, ...)
                    if type(balls)=="table" and looksLikeBalls(balls) and type(params)=="table" then
                        local dx = params.DirX or params.dx
                        local dy = params.DirY or params.dy
                        if type(dx)=="number" and type(dy)=="number" then
                            local cx,cy = readXY(balls[0])
                            if cx and cy then
                                local okP,p = pcall(Physics.Predict, balls, cx, cy, dx, dy)
                                if okP and type(p)=="table" then
                                    ST.lastPredict = {
                                        balls=balls, cueX=cx, cueY=cy,
                                        dx=dx, dy=dy, pred=p, time=os.clock(),
                                    }
                                end
                            end
                        end
                    end
                    return res
                end
            end)
            if ok12 then hookedPhysics.Simulate = origSimulate end
        end
    end

    for _,name in ipairs({"Render","Update","SetState","Sync","Apply","Refresh"}) do
        local f = TableView[name]
        if type(f)=="function" then
            local ok13 = pcall(function()
                TableView[name] = function(self, state, ...)
                    ST.lastView = self
                    if type(state)=="table" then
                        local b = extractBalls(state)
                        if b then CACHE.byView[self] = b end
                    end
                    return f(self, state, ...)
                end
            end)
            if ok13 then hookedView[name] = f end
        end
    end

    -- TableUpdate
    pcall(function()
        local RE = ReplicatedStorage.Packages.Knit.Services.BilliardService.RE
        local TableUpdate = RE:WaitForChild("TableUpdate", 5)
        if TableUpdate then
            TableUpdate.OnClientEvent:Connect(function(u)
                pcall(function()
                    if type(u)~="table" then return end
                    if not isPlayerInGame(u.Players) then return end
                    LIVE.myTableId = u.Id
                    local parsed,ids,cnt = parseFlatBalls(u.Balls)
                    if parsed and cnt and cnt>0 then
                        LIVE.balls = parsed; LIVE.activeIds = ids
                    elseif parsed and cnt==0 then
                        LIVE.balls = nil; LIVE.activeIds = nil
                    end
                    LIVE.mode = u.Mode
                    LIVE.level = u.Level or u.Pro
                    LIVE.target = u.Target
                    LIVE.updateTime = os.clock()
                end)
            end)
        end
    end)

    cleanup = function()
        if ST.drawn then hideAll(); ST.drawn=false end
        if ST.needNativeHide and ST.lastData and origHide then
            ST.needNativeHide=false
            pcall(origHide, ST.lastData.view)
        end
        setHud(false)
        SIM.good, SIM.goodSig, SIM.drawnD, ST.curSig, ST.failSig = nil,nil,nil,nil,nil
        SIM.token=SIM.token+1; SIM.runningSig=nil
    end

    ST.update = function(now)
        if not ST.active then return end

        if now - (ST.lastHideCheck or 0) >= 0.25 then
            ST.lastHideCheck = now
            pcall(applyViewHide, true)
        end

        if (not ST.guideOn or not ST.lastData) and ST.lastPredict and now-ST.lastPredict.time<=0.25 then
            local p=ST.lastPredict.pred
            if type(p)=="table" and type(p.X or p.x)=="number" and type(p.Y or p.y)=="number" then
                local view=ST.lastView
                if not view then for v in pairs(CACHE.byView) do view=v; break end end
                if not view then for v in pairs(CACHE.scanned) do view=v; break end end
                if not view and ST.lastData then view=ST.lastData.view end
                if view and type(ST.lastPredict.cueX)=="number" and type(ST.lastPredict.cueY)=="number" then
                    local viewChanged=(ST.lastData~=nil) and (ST.lastData.view~=view)
                    if viewChanged then ST.cueMatched, ST.mismatchSince = false, nil end
                    ST.lastData={view=view,cueX=ST.lastPredict.cueX,cueY=ST.lastPredict.cueY,pred=p}
                    ST.guideOn=true; ST.offSince=nil; ST.needNativeHide=true
                end
            end
        end

        if ST.guideOn and ST.offSince and now-ST.offSince>T.HIDE_GRACE then ST.guideOn=false end
        if not ST.guideOn or not ST.lastData then cleanup(); return end

        local d=ST.lastData
        local src,srcName2,consistent,activeIds=currentBallSource(d.view,d.cueX,d.cueY,now)
        if srcName2~=ST.sourceName then ST.sourceName=srcName2 end

        do
            local cx,cy=readXY(src and src[0])
            if cx then
                local dd=(cx-d.cueX)^2+(cy-d.cueY)^2
                if dd<0.0025 then ST.cueMatched, ST.mismatchSince = true, nil
                elseif ST.cueMatched and dd>0.09 then
                    ST.mismatchSince=ST.mismatchSince or now
                    if now-ST.mismatchSince>0.3 then ST.guideOn=false; cleanup(); return end
                else ST.mismatchSince=nil end
            end
        end

        if now-ST.lastDetect>=T.DETECT_INTERVAL then
            ST.lastDetect=now
            if consistent then pcall(updateRules, src) end
        end

        updatePower(now)
        local power,psrc=effectivePower()
        power=math.floor(power*100+0.5)/100
        PWR.curPower,PWR.curPowerSrc=power,psrc
        setHud(true)

        local sig,dx,dy=computeSig(d,src,power,activeIds)
        if not sig then return end

        if sig~=ST.curSig then
            ST.curSig, ST.sigTime = sig, now
            SIM.token=SIM.token+1; SIM.runningSig=nil
        end

        if FAST_OK or CAN_MUTATE then
            if SIM.goodSig~=sig and ST.failSig~=sig and now-SIM.lastRT>=SIM.rtInterval then
                SIM.lastRT=now
                local map=snapshot(src,d.cueX,d.cueY,d.pred,activeIds)
                local ok14,res,took,horizon=simulate(map,dx,dy,power)
                SIM.stats.sims=SIM.stats.sims+1
                SIM.stats.simMs=SIM.stats.simMs+took*1000
                if took*1000>SIM.stats.maxMs then SIM.stats.maxMs=took*1000 end
                if ok14 and type(res)=="table" then
                    local truncated=(res.Time or 0)>=horizon-0.02
                    local ok15,D=pcall(buildDraw,res,makeCtx(map),truncated)
                    if ok15 then SIM.good,SIM.goodSig,SIM.goodTime=D,sig,now
                    else ST.failSig=sig end
                else
                    ST.failSig=sig; SIM.stats.simFails=SIM.stats.simFails+1
                end
                SIM.rtEma=(SIM.rtEma==0) and took or (SIM.rtEma*0.7+took*0.3)
                SIM.rtInterval=math.clamp(SIM.rtEma/T.RT_CPU_SHARE, T.RT_MIN_INTERVAL, 0.25)
            end
        end

        if SIM.good and SIM.goodSig~=sig and (ST.failSig==sig or SIM.failedSig==sig) and now-SIM.goodTime>0.5 then
            SIM.good, SIM.drawnD = nil, nil
        end

        if SIM.good then
            if SIM.good~=SIM.drawnD then
                if not visualSame(SIM.good,SIM.drawnD) then
                    beginFrame()
                    local ok16,_err=pcall(function() drawPaths(d.view,SIM.good) end)
                    endFrame()
                    ST.drawn=true; SIM.stats.redraws=SIM.stats.redraws+1
                    if ok16 then SIM.drawnD=SIM.good else SIM.drawnD=nil end
                else SIM.drawnD=SIM.good end
            end
        else
            SIM.stats.quick=SIM.stats.quick+1
            beginFrame()
            local ok16,_err=pcall(function() drawQuick(d.view,d) end)
            endFrame()
            ST.drawn,SIM.drawnD=true,nil
        end

        updatePocketRings(d.view, SIM.good and SIM.good.pockets, now)
    end

    frameConn=RunService.RenderStepped:Connect(function()
        pcall(function()
            if not ST.active then return end
            pcall(ST.update, os.clock())
        end)
    end)

    setEnabled = function(on)
        ST.active=on
        applyViewHide(on)
        if not on then
            hideAll(); ST.drawn=false
            if ST.lastData and origHide then pcall(origHide,ST.lastData.view) end
        end
        setEnabledVisual(on)
        setStatus(on and "ON • PRO Ready" or "OFF", false)
    end

    local API = {
        t = function() setEnabled(not ST.active) end,
        p=function(p) T.ASSUMED_POWER=math.clamp(p or 0.5,0,1) end,
        L=function(p) if type(p)=="number" then PWR.manualPower=math.clamp(p,0,1) else PWR.manualPower=nil end end,
        s=function(x,y) T.SPIN_X=math.clamp(x or 0,-1,1); T.SPIN_Y=math.clamp(y or 0,-1,1) end,
        m=function(m) if m==8 or m==9 then DET.manualMode=m else DET.manualMode=nil end end,
        g=function(g)
            local s=string.lower(tostring(g or ""))
            if s=="solid" or s=="kecil" or s=="penuh" then DET.manualGroup="Solid"
            elseif s=="stripe" or s=="besar" or s=="belang" then DET.manualGroup="Stripe"
            elseif s=="open" or s=="bebas" then DET.manualGroup="Open"
            else DET.manualGroup=nil end
        end,
        i=function()
            _print("[Line v18.4.0] source="..tostring(ST.sourceName).." | active="..tostring(ST.active).." | guideOn="..tostring(ST.guideOn))
            _print("   PRO="..tostring(isProMode()).." | lastPredict="..(ST.lastPredict and "ada" or "nil"))
        end,
        r=function()
            _print("[Line] MODE="..(DET.R.mode==9 and "9-BALL" or "8-BALL").." | GRUP="..DET.R.group.." | PRO="..tostring(isProMode()))
        end,
        pro=function() return isProMode() end,
        S=function() return SIM.stats end,
        o=function() return ST.active end,
        x=function()
            ST.active=false
            applyViewHide(false)
            SIM.token=SIM.token+1
            if frameConn then frameConn:Disconnect() end
            pcall(function() CFG.MaxTime=ORIG_MAXTIME end)
            TableView.ShowGuide=origShow
            TableView.HideGuide=origHide
            for n,f in pairs(hookedPhysics) do pcall(function() Physics[n]=f end) end
            for n,f in pairs(hookedView) do pcall(function() TableView[n]=f end) end
            hideAll()
            for _,s in ipairs(BEAM.segs) do pcall(function() s.a0:Destroy(); s.a1:Destroy(); s.beam:Destroy() end) end
            for _,p in ipairs(BEAM.dots) do pcall(function() p:Destroy() end) end
            for _,p in ipairs(BEAM.pocketParts) do pcall(function() p:Destroy() end) end
            pcall(function() BEAM.folder:Destroy() end)
            pcall(function() if GUI_HUD.hudGui then GUI_HUD.hudGui:Destroy() end end)
            pcall(function() if gui then gui:Destroy() end end)
        end,
    }

    _G._z = API
    if type(getgenv) == "function" then
        local env = getgenv()
        if type(env) == "table" then env._z = API end
    end

    -- Hubungkan tombol GUI
    toggle.MouseButton1Click:Connect(function()
        pcall(function() API.t() end)
    end)
    closeBtn.MouseButton1Click:Connect(function()
        pcall(function() API.x() end)
    end)
    UserInputService.InputBegan:Connect(function(input, gameProcessed)
        pcall(function()
            if gameProcessed then return end
            if input.KeyCode==Enum.KeyCode.RightShift then API.t() end
        end)
    end)

    setEnabled(true)
    setMinimized(false)
end

task.spawn(function()
    local ok, err = pcall(safeSpawnSetup)
    if not ok then
        setStatus("FATAL ERROR: " .. tostring(err), true)
        _G._zerr = tostring(err)
        if type(getgenv) == "function" then
            local env = getgenv()
            if type(env) == "table" then env._zerr = tostring(err) end
        end
    end
end)