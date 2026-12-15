--[[
    BILLIARD EXTENDED LINE v18.3.4 — SILENT + MOBILE UI BUILD
    Title: GATAA BILYARD ALAM VC
    ✅ Base: v18.3.3 (anti-kedip, pindah meja, red dead-end, garis ke pocket penuh)
    ✅ TableUpdate hook: liveBalls + liveActiveIds (buang bola yang sudah masuk lubang)
    ✅ snapshot filter: cegah ghost/potted ball disimulasikan -> garis oren liar hilang
    ✅ Garis oren (C_OBJ) hanya untuk bola aktif lain yang benar-benar kena (combo/cluster)
    ✅ Silent mode: print/warn shadowed, semua handler pcall, instance names obfuscated
    ✅ Mobile UI: IS_MOBILE flag, HUD lebih kecil, UIScale auto-scale panel
]]

-- ═══ SILENT MODE — shadow print/warn lokal ═══
local print = function() end
local warn  = function() end

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players           = game:GetService("Players")
local RunService        = game:GetService("RunService")
local UserInputService  = game:GetService("UserInputService")

local IS_MOBILE = UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled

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
-- TUNABLE
-- ══════════════════════════════════════════════════════
local ASSUMED_POWER       = 0.80
local MIN_FALLBACK_POWER  = 0.80
local SPIN_X, SPIN_Y      = 0, 0
local LINE_SECONDS        = 8.0
local RT_MIN_INTERVAL     = 0.016
local RT_CPU_SHARE        = 0.25
local HIDE_GRACE          = 0.25
local DEBOUNCE            = 0.06
local DETECT_INTERVAL     = 0.5
local SHOW_HUD            = true
local MAX_RAIL_BOUNCES    = 8
local SLIDE_SAMPLES       = 4
local POCKET_COMMIT_DELAY = 0.10
local BEAM_POS_TOLERANCE  = 0.10
local CUE_CONSISTENCY_R   = 0.5
local POWER_SMOOTH_WINDOW = 3

local CFG       = BilliardConfig.Physics
local RollDrag  = CFG.RollDrag
local u146      = CFG.RollFriction / CFG.RollDrag
local Radius    = Physics.Radius
local Pockets   = Physics.Pockets

local ORIGINAL_VIEW = {
    ObjectLine = BilliardConfig.View.ObjectLine,
    CueLine    = BilliardConfig.View.CueLine,
    GuideWidth = BilliardConfig.View.GuideWidth,
    GuideColor = BilliardConfig.View.GuideColor,
}

local function applyViewHide(on)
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

local origSimulate = Physics.Simulate
if type(origSimulate) ~= "function" then return end

local ORIG_MAXTIME = CFG.MaxTime
local CAN_MUTATE   = pcall(function() CFG.MaxTime = ORIG_MAXTIME end)

local function runSync(map, dx, dy, horizon, power)
    local t0 = os.clock()
    pcall(function() CFG.MaxTime = horizon end)
    local ok, res = pcall(origSimulate, map, {
        DirX = dx, DirY = dy, Power = power or ASSUMED_POWER, SpinX = SPIN_X, SpinY = SPIN_Y,
    })
    pcall(function() CFG.MaxTime = ORIG_MAXTIME end)
    return ok, res, os.clock() - t0
end

-- ══════════════════════════════════════════════════════
-- FAST SIM
-- ══════════════════════════════════════════════════════
local FastSim = {}
do
    local sqrt, abs, log, exp, huge = math.sqrt, math.abs, math.log, math.exp, math.huge
    local TB    = BilliardConfig.Table
    local PH    = BilliardConfig.Physics
    local HalfX, HalfY = Physics.HalfX, Physics.HalfY
    local R     = Physics.Radius
    local CM, SM = TB.CornerMouth, TB.SideMouth
    local Pk, Jaws = Physics.Pockets, Physics.Jaws
    local SF    = PH.SlideFriction
    local RD    = PH.RollDrag
    local U146  = PH.RollFriction / PH.RollDrag
    local STEP  = 1 / PH.StepRate
    local D     = 2 * R
    local D2    = D * D
    local U12   = D + (PH.ContactSlop or 0.003)
    local U13   = U12 * U12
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

    local function emit(i, imp)
        local n = nkeys
        keys[n + 1] = i;      keys[n + 2] = T0[i];  keys[n + 3] = X0[i];  keys[n + 4] = Y0[i]
        keys[n + 5] = VX0[i]; keys[n + 6] = VY0[i]; keys[n + 7] = AX[i];  keys[n + 8] = AY[i]
        keys[n + 9] = SX0[i]; keys[n + 10] = SY0[i]; keys[n + 11] = imp or 0
        nkeys = n + 11
    end

    local function rekey(i, t, x, y, vx, vy, sx, sy, imp)
        local slx, sly = vx - sx, vy - sy
        local slip = sqrt(slx * slx + sly * sly)
        T0[i] = t; X0[i] = x; Y0[i] = y; VX0[i] = vx; VY0[i] = vy
        if not (slip > 1e-6) then
            local sp = sqrt(vx * vx + vy * vy)
            AX[i] = 0; AY[i] = 0; SX0[i] = vx; SY0[i] = vy
            if not (sp > 1e-6) then
                VX0[i] = 0; VY0[i] = 0; SX0[i] = 0; SY0[i] = 0
                TEND[i] = huge; stopped[i] = true
            else
                TEND[i] = t + log((sp + U146) / U146) / RD
                stopped[i] = false
            end
        else
            AX[i] = -SF * slx / slip; AY[i] = -SF * sly / slip
            SX0[i] = sx; SY0[i] = sy
            TEND[i] = t + slip / (3.5 * SF)
            stopped[i] = false
        end
        CX[i] = x; CY[i] = y
        CVX[i] = VX0[i]; CVY[i] = VY0[i]
        CSX[i] = SX0[i]; CSY[i] = SY0[i]
        if imp ~= nil then emit(i, imp) end
    end

    local function sample(i, t)
        local dt = t - T0[i]
        local ax, ay = AX[i], AY[i]
        if ax == 0 and ay == 0 then
            local vx, vy = VX0[i], VY0[i]
            local sp = sqrt(vx * vx + vy * vy)
            if not (sp > 0) then
                CX[i] = X0[i]; CY[i] = Y0[i]; CVX[i] = 0; CVY[i] = 0; CSX[i] = 0; CSY[i] = 0
                return
            end
            local dist, spd
            if dt > 0 then
                local tt = dt
                if dt >= (TEND[i] - T0[i]) - 1e-9 then
                    local tstop = log((sp + U146) / U146) / RD
                    if tstop <= dt then tt = tstop end
                end
                local e = exp(-RD * tt)
                dist = (sp + U146) * (1 - e) / RD - U146 * tt
                spd = (sp + U146) * e - U146
                if spd < 0 then spd = 0 end
            else
                dist, spd = 0, sp
            end
            local ux, uy = vx / sp, vy / sp
            CX[i] = X0[i] + ux * dist; CY[i] = Y0[i] + uy * dist
            local cvx, cvy = ux * spd, uy * spd
            CVX[i] = cvx; CVY[i] = cvy; CSX[i] = cvx; CSY[i] = cvy
        else
            CX[i] = X0[i] + VX0[i] * dt + 0.5 * ax * dt * dt
            CY[i] = Y0[i] + VY0[i] * dt + 0.5 * ay * dt * dt
            CVX[i] = VX0[i] + ax * dt; CVY[i] = VY0[i] + ay * dt
            CSX[i] = SX0[i] - 2.5 * ax * dt; CSY[i] = SY0[i] - 2.5 * ay * dt
        end
    end

    local function bounce(i, nx, ny, coef)
        local vx, vy = CVX[i], CVY[i]
        local vn = vx * nx + vy * ny
        if vn >= 0 then return false end
        local f = -vn / RAILHS
        if f > 1 then f = 1 end
        local b = coef - (coef - RAILH) * f
        local tx, ty = -ny, nx
        local vt = vx * tx + vy * ty
        local st = CSX[i] * tx + CSY[i] * ty
        vt = vt * GRIP
        if i == 0 and spinXv ~= 0 then
            vt = vt + spinXv * -vn * SIDEF
            spinXv = spinXv * SIDED
        end
        rekey(i, curT, CX[i], CY[i], tx * vt - nx * vn * b, ty * vt - ny * vn * b, tx * st, ty * st, vn)
        return true
    end

    local function contactBack(a, b)
        local dx = CX[b] - CX[a]
        local dy = CY[b] - CY[a]
        local dvx = CVX[b] - CVX[a]
        local dvy = CVY[b] - CVY[a]
        local reach = U12 + (abs(dvx) + abs(dvy)) * STEP
        if reach <= abs(dx) or reach <= abs(dy) then return nil end
        local d2 = dx * dx + dy * dy
        local v2 = dvx * dvx + dvy * dvy
        local pv = dx * dvx + dy * dvy
        local tb
        if not (d2 < D2) then
            if v2 > 1e-6 and pv > 0 then
                local disc = pv * pv - v2 * (d2 - D2)
                if disc > 0 then tb = (pv + sqrt(disc)) / v2 end
            end
        elseif not (v2 > 1e-6) then
            tb = 0
        else
            tb = (pv + sqrt(pv * pv + v2 * (D2 - d2))) / v2
        end
        if not tb then
            if D2 <= d2 and pv < 0 and v2 > 1e-6 and d2 - pv * pv / v2 < D2 then return nil end
            if not (d2 < U13) then
                if v2 > 1e-6 and pv > 0 then
                    local disc = pv * pv - v2 * (d2 - U13)
                    if disc > 0 then tb = (pv + sqrt(disc)) / v2 end
                end
            elseif not (v2 > 1e-6) then
                tb = 0
            else
                tb = (pv + sqrt(pv * pv + v2 * (U13 - d2))) / v2
            end
        end
        if not tb then return nil end
        if U13 <= d2 and STEP < tb then return nil end
        if tb > STEP then tb = STEP end
        local back = tb
        local m1, m2 = curT - T0[a], curT - T0[b]
        if m1 < back then back = m1 end
        if m2 < back then back = m2 end
        if back < 0 then back = 0 end
        return back, tb
    end

    local function nearestPocket(x, y)
        local bi, bd = 1, huge
        for i = 1, NPK do
            local p = Pk[i]
            local dx, dy = x - p[1], y - p[2]
            local d = dx * dx + dy * dy
            if d < bd then bi, bd = i, d end
        end
        return bi
    end

    local function pot(k, pocket)
        alive[k] = false; stopped[k] = true
        pots[#pots + 1] = { Ball = k, Pocket = pocket, T = curT }
    end

    local cand, nc = {}, 0

    function FastSim.run(balls, params, horizon)
        keys, nkeys, pots, first, curT = {}, 0, {}, nil, 0
        for i = 0, 15 do
            local b = balls[i]
            if b then
                alive[i] = true; stopped[i] = true
                T0[i] = 0; X0[i] = b.x; Y0[i] = b.y
                VX0[i] = 0; VY0[i] = 0; AX[i] = 0; AY[i] = 0; SX0[i] = 0; SY0[i] = 0
                TEND[i] = huge
                CX[i] = b.x; CY[i] = b.y; CVX[i] = 0; CVY[i] = 0; CSX[i] = 0; CSY[i] = 0
            else
                alive[i] = false; stopped[i] = true
            end
        end

        local dx, dy = params.DirX or 1, params.DirY or 0
        local len = sqrt(dx * dx + dy * dy)
        if len <= 0 then dx, dy, len = 1, 0, 1 end
        dx, dy = dx / len, dy / len
        local pw = params.Power or 0
        if pw < 0 then pw = 0 elseif pw > 1 then pw = 1 end
        local speed = MINS + (MAXS - MINS) * pw
        local sxp = params.SpinX or 0
        if sxp < -1 then sxp = -1 elseif sxp > 1 then sxp = 1 end
        spinXv = sxp
        local syp = params.SpinY or 0
        if syp < -1 then syp = -1 elseif syp > 1 then syp = 1 end
        if alive[0] then
            local s3 = speed * SPINR * syp
            rekey(0, 0, CX[0], CY[0], dx * speed, dy * speed, dx * s3, dy * s3, 0)
        end

        local maxT = horizon or PH.MaxTime
        while curT < maxT do
            curT = curT + STEP
            local t = curT

            local nm = 0
            for j = 0, 15 do
                if alive[j] and not stopped[j] then
                    while TEND[j] <= t do
                        local te = TEND[j]
                        sample(j, te)
                        if AX[j] ~= 0 or AY[j] ~= 0 then
                            rekey(j, te, CX[j], CY[j], CVX[j], CVY[j], CVX[j], CVY[j], 0)
                        else
                            T0[j] = te; X0[j] = CX[j]; Y0[j] = CY[j]
                            VX0[j] = 0; VY0[j] = 0; AX[j] = 0; AY[j] = 0; SX0[j] = 0; SY0[j] = 0
                            TEND[j] = huge; stopped[j] = true
                            CVX[j] = 0; CVY[j] = 0; CSX[j] = 0; CSY[j] = 0
                            emit(j, 0)
                        end
                    end
                    if not stopped[j] then
                        sample(j, t)
                        nm = nm + 1
                        moving[nm] = j
                    end
                end
            end

            if nm == 0 then break end

            for m = 1, nm do
                local k = moving[m]
                local x, y = CX[k], CY[k]
                if abs(x) > HalfX - 1.6 or abs(y) > HalfY - 1.6 then
                    for pi = 1, NPK do
                        local p = Pk[pi]
                        local ddx, ddy = x - p[1], y - p[2]
                        if ddx * ddx + ddy * ddy < p[3] * p[3] then
                            pot(k, pi)
                            break
                        end
                    end
                    if alive[k] then
                        if HalfX + OUTM < abs(x) or HalfY + OUTM < abs(y) then
                            pot(k, nearestPocket(x, y))
                        end
                    end
                end
            end

            for m = 1, nm do
                local i = moving[m]
                if alive[i] and not stopped[i] then
                    local x, y = CX[i], CY[i]
                    if abs(x) >= HalfX - R or abs(y) >= HalfY - R then
                        if x > HalfX - R then
                            if CVX[i] > 0 and not (HalfY - CM < abs(y)) then
                                CX[i] = 2 * (HalfX - R) - x
                                bounce(i, -1, 0, RAILB)
                            end
                        elseif x < -HalfX + R and CVX[i] < 0 then
                            if not (HalfY - CM < abs(y)) then
                                CX[i] = 2 * (-HalfX + R) - x
                                bounce(i, 1, 0, RAILB)
                            end
                        end

                        local y2, xx = CY[i], CX[i]
                        if y2 > HalfY - R and CVY[i] > 0 then
                            if not (abs(xx) > HalfX - CM or abs(xx) < SM) then
                                CY[i] = 2 * (HalfY - R) - y2
                                bounce(i, 0, -1, RAILB)
                            end
                        elseif y2 < -HalfY + R and CVY[i] < 0 then
                            if not (abs(xx) > HalfX - CM or abs(xx) < SM) then
                                CY[i] = 2 * (-HalfY + R) - y2
                                bounce(i, 0, 1, RAILB)
                            end
                        end

                        for j = 1, NJAW do
                            local jw = Jaws[j]
                            local jdx, jdy = CX[i] - jw[1], CY[i] - jw[2]
                            local d2 = jdx * jdx + jdy * jdy
                            if d2 < R * R and d2 > 0 then
                                local dist = sqrt(d2)
                                local nx, ny = jdx / dist, jdy / dist
                                if CVX[i] * nx + CVY[i] * ny < 0 then
                                    CX[i] = jw[1] + nx * R
                                    CY[i] = jw[2] + ny * R
                                    bounce(i, nx, ny, JAWB)
                                    break
                                end
                            end
                        end
                    end
                end
            end

            nc = 0
            for m = 1, nm do
                local a = moving[m]
                if alive[a] and not stopped[a] then
                    local ax_, ay_ = CX[a], CY[a]
                    local avx, avy = CVX[a], CVY[a]
                    for o = 0, 15 do
                        if o ~= a and alive[o] and (stopped[o] or a < o) then
                            local ddx = CX[o] - ax_
                            local ddy = CY[o] - ay_
                            local rvx = CVX[o] - avx
                            local rvy = CVY[o] - avy
                            if rvx < 0 then rvx = -rvx end
                            if rvy < 0 then rvy = -rvy end
                            local reach = U12 + (rvx + rvy) * STEP
                            if ddx < reach and ddx > -reach and ddy < reach and ddy > -reach then
                            local p, q = a, o
                            if o < a then p, q = o, a end
                            local back = contactBack(p, q)
                            if back then
                                nc = nc + 1
                                local c = cand[nc]
                                if c then c[1], c[2], c[3] = p, q, back
                                else cand[nc] = { p, q, back } end
                            end
                            end
                        end
                    end
                end
            end
            if nc > 0 then
                local list = cand
                if nc > 1 then
                    list = {}
                    for i = 1, nc do list[i] = cand[i] end
                    table.sort(list, function(x, y)
                        if x[1] ~= y[1] then return x[1] < y[1] end
                        return x[2] < y[2]
                    end)
                    table.sort(list, function(a1, a2)
                        local v1 = a1[3]
                        return a2[3] < v1
                    end)
                end
                for ci = 1, nc do
                    local c = list[ci]
                    local a, b = c[1], c[2]
                    local back, tb = contactBack(a, b)
                    if back then
                        local ct = curT - back
                        local did = false
                        if back > 0 then sample(a, ct); sample(b, ct) end
                        local pdx, pdy = CX[b] - CX[a], CY[b] - CY[a]
                        local dist = sqrt(pdx * pdx + pdy * pdy)
                        local nx, ny
                        if back + 1e-9 < tb then
                            local ex = tb - back
                            local qx = pdx - (CVX[b] - CVX[a]) * ex
                            local qy = pdy - (CVY[b] - CVY[a]) * ex
                            local ql = sqrt(qx * qx + qy * qy)
                            if ql > 0 then nx, ny = qx / ql, qy / ql end
                        elseif dist > 0 then
                            nx, ny = pdx / dist, pdy / dist
                        end
                        if nx then
                            local rel = (CVX[a] - CVX[b]) * nx + (CVY[a] - CVY[b]) * ny
                            if rel > 0 then
                                local imp = (1 + BALLB) / 2 * rel
                                local half = (D - dist) / 2
                                if half < 0 then half = 0 end
                                rekey(a, ct, CX[a] - nx * half, CY[a] - ny * half,
                                    CVX[a] - imp * nx, CVY[a] - imp * ny, CSX[a], CSY[a], rel)
                                rekey(b, ct, CX[b] + nx * half, CY[b] + ny * half,
                                    CVX[b] + imp * nx, CVY[b] + imp * ny, CSX[b], CSY[b], rel)
                                if a == 0 and first == nil then first = b end
                                did = true
                            end
                        end
                        if back > 0 or did then sample(a, curT); sample(b, curT) end
                    end
                end
            end
        end

        for i = 0, 15 do
            if alive[i] and not stopped[i] then
                sample(i, curT)
                local x, y = CX[i], CY[i]
                T0[i] = curT; X0[i] = x; Y0[i] = y
                VX0[i] = 0; VY0[i] = 0; AX[i] = 0; AY[i] = 0; SX0[i] = 0; SY0[i] = 0
                TEND[i] = huge; stopped[i] = true
                CVX[i] = 0; CVY[i] = 0; CSX[i] = 0; CSY[i] = 0
                emit(i, 0)
            end
        end

        for _ = 1, 4 do
            local changed = false
            for i13 = 0, 14 do
                if alive[i13] then
                    for i14 = i13 + 1, 15 do
                        if alive[i14] then
                            local ddx, ddy = CX[i14] - CX[i13], CY[i14] - CY[i13]
                            local d2 = ddx * ddx + ddy * ddy
                            if d2 < D2 - 1e-6 and d2 > 0 then
                                local dist = sqrt(d2)
                                local push = (D - dist) / 2 + 0.0001
                                local nx, ny = ddx / dist, ddy / dist
                                CX[i13] = CX[i13] - nx * push; CY[i13] = CY[i13] - ny * push
                                CX[i14] = CX[i14] + nx * push; CY[i14] = CY[i14] + ny * push
                                for s = 1, 2 do
                                    local i = (s == 1) and i13 or i14
                                    local x, y = CX[i], CY[i]
                                    if not (HalfY - CM < abs(y)) then
                                        x = math.max(-HalfX + R, math.min(HalfX - R, x))
                                    end
                                    local inMouth = true
                                    if not (HalfX - CM < abs(x)) then inMouth = abs(x) < SM end
                                    if not inMouth then
                                        y = math.max(-HalfY + R, math.min(HalfY - R, y))
                                    end
                                    T0[i] = curT; X0[i] = x; Y0[i] = y
                                    VX0[i] = 0; VY0[i] = 0; AX[i] = 0; AY[i] = 0; SX0[i] = 0; SY0[i] = 0
                                    TEND[i] = huge; stopped[i] = true
                                    CX[i] = x; CY[i] = y; CVX[i] = 0; CVY[i] = 0; CSX[i] = 0; CSY[i] = 0
                                    emit(i, 0)
                                end
                                changed = true
                            end
                        end
                    end
                end
            end
            if not changed then break end
        end

        local final = {}
        for i = 0, 15 do
            if alive[i] then final[i] = { x = CX[i], y = CY[i] } end
        end
        return { Keys = keys, Pots = pots, First = first, Final = final, Time = curT }
    end
end

-- Self-check
local FAST_OK, FAST_WHY = false, "belum dicek"

local function sameSim(a, b)
    if #a.Pots ~= #b.Pots then return false, "jumlah bola masuk" end
    for i, p in ipairs(a.Pots) do
        local q = b.Pots[i]
        if p.Ball ~= q.Ball or p.Pocket ~= q.Pocket then return false, "kantong" end
    end
    if a.First ~= b.First then return false, "bola pertama" end
    for id = 0, 15 do
        local x, y = a.Final[id], b.Final[id]
        if (x == nil) ~= (y == nil) then return false, "bola akhir" end
        if x and (math.abs(x.x - y.x) > 1e-5 or math.abs(x.y - y.y) > 1e-5) then return false, "posisi akhir" end
    end
    if #a.Keys ~= #b.Keys then return false, "jumlah keyframe" end
    return true
end

local function selfCheck()
    if not (Physics.Jaws and Physics.Pockets) then return false, "Physics.Jaws/Pockets tidak ada" end
    local balls = {
        [0] = { x = -6.0, y = 0.4 }, [1] = { x = -1.5, y = 1.1 }, [2] = { x = 2.0, y = -2.2 },
        [3] = { x = 4.5, y = 0.2 }, [8] = { x = 0.5, y = 3.0 }, [9] = { x = -3.0, y = -3.0 },
        [10] = { x = 7.0, y = 3.5 }, [11] = { x = -8.0, y = -1.0 },
    }
    local shots = {
        { DirX = 0.93, DirY = 0.37, Power = 0.55, SpinX = 0, SpinY = 0 },
        { DirX = -0.3, DirY = -0.95, Power = 0.9, SpinX = 0.3, SpinY = -0.2 },
        { DirX = 0.6, DirY = -0.8, Power = 0.35, SpinX = 0, SpinY = 0.4 },
        { DirX = 1, DirY = 0.02, Power = 1, SpinX = 0, SpinY = 0 },
    }
    for i, sh in ipairs(shots) do
        local okR, ref = pcall(origSimulate, balls, sh)
        local okF, fast = pcall(FastSim.run, balls, sh, nil)
        if not (okR and type(ref) == "table") then return false, "Physics.Simulate error" end
        if not (okF and type(fast) == "table") then return false, "simulasi cepat error: " .. tostring(fast) end
        local same, why = sameSim(ref, fast)
        if not same then return false, "tembakan " .. i .. ": " .. why end
    end
    return true, "identik"
end

do
    local ok, a, b = pcall(selfCheck)
    if ok then FAST_OK, FAST_WHY = a, b else FAST_OK, FAST_WHY = false, tostring(a) end
end

local manualPower = nil
local curPower, curPowerSrc = ASSUMED_POWER, "tebakan"
local manualMode, manualGroup = nil, nil

local function getBallGroup(id)
    if id == 0 then return "Cue" end
    if id == 8 then return "Eight" end
    if id >= 1 and id <= 7 then return "Solid" end
    if id >= 9 and id <= 15 then return "Stripe" end
    return "Unknown"
end

local function t2w(view, tx, ty)
    local ok, cf = pcall(view.ToWorld, view, tx, ty)
    if ok and cf then
        if typeof(cf) == "Vector3" then return cf + Vector3.new(0, 0.5, 0) end
        return cf.Position + Vector3.new(0, 0.5, 0)
    end
    return Vector3.new(tx, 0.8, ty)
end

local lastWarn = nil
local function warnOnce(msg)
    msg = tostring(msg)
    if msg ~= lastWarn then lastWarn = msg; warn("[Line v18.3.4] " .. msg) end
end

-- ══════════════════════════════════════════════════════
-- ⭐ TABLEUPDATE HOOK (BUANG BOLA YANG SUDAH MASUK LUBANG)
-- ══════════════════════════════════════════════════════
local myTableId = nil
local liveBalls = nil
local liveActiveIds = nil
local liveMode = nil
local liveTarget = nil
local liveUpdateTime = 0

local function parseFlatBalls(flat)
    if type(flat) ~= "table" then return nil, 0 end
    local out, ids, count = {}, {}, 0
    for i = 1, #flat, 3 do
        local id, x, y = flat[i], flat[i+1], flat[i+2]
        if type(id) == "number" and type(x) == "number" and type(y) == "number" then
            out[id] = { x = x, y = y }
            ids[id] = true
            count = count + 1
        end
    end
    return out, ids, count
end

local function isPlayerInGame(players)
    if type(players) ~= "table" then return false end
    for _, p in ipairs(players) do
        if type(p) == "table" and p.UserId == LocalPlayer.UserId then
            return true
        end
    end
    return false
end

pcall(function()
    local RE = ReplicatedStorage.Packages.Knit.Services.BilliardService.RE
    local TableUpdate = RE:WaitForChild("TableUpdate", 5)
    if TableUpdate then
        TableUpdate.OnClientEvent:Connect(function(u)
            pcall(function()
                if type(u) ~= "table" then return end
                if not isPlayerInGame(u.Players) then return end
                myTableId = u.Id
                local parsed, ids, cnt = parseFlatBalls(u.Balls)
                if parsed and cnt > 0 then
                    liveBalls = parsed
                    liveActiveIds = ids
                end
                liveMode = u.Mode
                liveTarget = u.Target
                liveUpdateTime = os.clock()
            end)
        end)
    end
end)

-- ══════════════════════════════════════════════════════
-- BALL SOURCE + HOOKS (PER-VIEW)
-- ══════════════════════════════════════════════════════
local capturedBalls = nil
local capturedPrimary = false
local tableStateByView = {}
local scannedBallsByView = {}
local lastScanByView = {}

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

local function extractBalls(state)
    if type(state) ~= "table" then return nil end
    local b = state.balls or state.Balls or state.Bola
    if looksLikeBalls(b) then return b end
    if looksLikeBalls(state) then return state end
    return nil
end

local function isBallActiveFlag(b)
    if type(b) ~= "table" then return false end
    if b.potted == true or b.inPocket == true or b.removed == true then return false end
    if b.alive == false or b.active == false or b.visible == false or b.onTable == false then return false end
    return true
end

local function isConsistent(src, cueX, cueY)
    if not src or not cueX or not cueY then return false end
    local cx, cy = readXY(src[0])
    if not cx then return false end
    local dx, dy = cx - cueX, cy - cueY
    return dx * dx + dy * dy < CUE_CONSISTENCY_R * CUE_CONSISTENCY_R
end

local hookedPhysics, hookedView = {}, {}

for _, name in ipairs({ "Predict", "IsFree", "NearestFree", "FreeSpot" }) do
    local f = Physics[name]
    if type(f) == "function" then
        local primary = (name == "Predict")
        local ok = pcall(function()
            Physics[name] = function(balls, ...)
                if type(balls) == "table" and balls ~= capturedBalls and (primary or not capturedPrimary)
                    and looksLikeBalls(balls) then
                    capturedBalls = balls
                    if primary then capturedPrimary = true end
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
                    local b = extractBalls(state)
                    if b then tableStateByView[self] = b end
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
        if seen[t] or depth > 2 then return end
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

local function currentBallSource(view, cueX, cueY, now)
    if liveBalls and liveActiveIds then
        return liveBalls, "table-update", true, liveActiveIds
    end
    if capturedBalls and isConsistent(capturedBalls, cueX, cueY) then
        return capturedBalls, "predict-hook", true, nil
    end
    local st = tableStateByView[view]
    if st and isConsistent(st, cueX, cueY) then
        return st, "state-per-view", true, nil
    end
    if now - (lastScanByView[view] or 0) > 1 then
        lastScanByView[view] = now
        scannedBallsByView[view] = findInView(view)
    end
    local sc = scannedBallsByView[view]
    if sc and isConsistent(sc, cueX, cueY) then
        return sc, "view-scan", true, nil
    end
    return nil, "inconsistent", false, nil
end

local function snapshot(src, cueX, cueY, pred, activeIds)
    local map = {}
    if src then
        for k, b in pairs(src) do
            if type(k) == "number" and k >= 1 and k <= 15 then
                local ok = true
                if activeIds then
                    if not activeIds[k] then ok = false end
                else
                    if not isBallActiveFlag(b) then ok = false end
                end
                if ok then
                    local x, y = readXY(b)
                    if x then map[k] = { x = x, y = y } end
                end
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

-- WARNA
local C_CUE    = Color3.fromRGB(255, 255, 255)
local C_AFTER  = Color3.fromRGB(0,   210, 255)
local C_OBJ    = Color3.fromRGB(255, 170,  40)
local C_RING   = Color3.fromRGB(160, 160, 160)
local C_RING_A = Color3.fromRGB(50,  255,  90)
local C_TARGET = Color3.fromRGB(90,  200, 80)
local C_BAD    = Color3.fromRGB(235, 60,   60)
local W_MAIN, W_AFTER, W_OBJ = 0.15, 0.12, 0.15

-- DETEKSI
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

local R = { mode = 8, modeSrc = "default", group = "Open", groupSrc = "default",
            set = {}, count = 0, key = "8|Open" }
local guiMode, guiGroup, inferMode = nil, nil, nil
local prevCount = 0

local function updateRules(src)
    local set, count, maxId = {}, 0, 0
    for id = 1, 15 do
        local b = src and src[id]
        if b and readXY(b) and isBallActiveFlag(b) then
            set[id] = true; count = count + 1; maxId = id
        end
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
    elseif liveMode then
        local lm = nil
        local ml = string.lower(tostring(liveMode))
        if ml:find("nine") or ml:find("9") then lm = 9
        elseif ml:find("eight") or ml:find("8") then lm = 8 end
        if lm then mode, msrc = lm, "table-update" end
    end
    if not mode then
        if guiMode then mode, msrc = guiMode, "gui"
        elseif inferMode then mode, msrc = inferMode, "bola"
        else mode, msrc = 8, "default" end
    end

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
    return { mode = R.mode, group = R.group, set = set, count = count, target = liveTarget }
end

local function makeLegal(ctx)
    local isBreak = (ctx.mode == 8 and ctx.count >= 15) or (ctx.mode == 9 and ctx.count >= 9)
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
        if ctx.mode == 9 then
            local tgt = (type(ctx.target) == "number") and ctx.target or low
            return (id == tgt) and C_TARGET or C_BAD
        end
        local g = getBallGroup(id)
        if ctx.group == "Open" then
            local others = 0
            for k = 1, 15 do
                if ctx.set[k] and k ~= 8 then others = others + 1 end
            end
            if others == 0 then return (g == "Eight") and C_TARGET or C_BAD end
            return (g ~= "Eight") and C_TARGET or C_BAD
        end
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
        local tgt = (type(liveTarget) == "number") and liveTarget or low
        body = tgt and ("TARGET: BOLA " .. tgt) or "-"
    elseif R.group == "Solid" then
        body = "KECIL / " .. W_SOLID .. " (1-7)"
    elseif R.group == "Stripe" then
        body = "BESAR / " .. W_STRIPE .. " (9-15)"
    else
        body = up(SG.Open or "MEJA BEBAS")
    end
    local pw = string.format("PWR %d%%%s", math.floor(curPower * 100 + 0.5),
        (curPowerSrc == "live" or curPowerSrc == "manual") and "" or "*")
    return head .. "  •  " .. body .. "  •  " .. pw
end

-- HUD (mobile: lebih ramping + posisi bawah topbar)
local hudGui, hudLabel, hudShown, hudLast = nil, nil, false, nil
if SHOW_HUD then
    pcall(function()
        local parent = (gethui and gethui()) or LocalPlayer:FindFirstChildOfClass("PlayerGui")
        hudGui = Instance.new("ScreenGui")
        hudGui.Name = "_zh"
        hudGui.ResetOnSpawn = false
        hudGui.DisplayOrder = 50
        hudGui.Parent = parent
        hudLabel = Instance.new("TextLabel")
        hudLabel.AnchorPoint = Vector2.new(0.5, 0)
        hudLabel.Position = UDim2.new(0.5, 0, 0, IS_MOBILE and 66 or 52)
        hudLabel.Size = UDim2.new(0, IS_MOBILE and 280 or 410, 0, IS_MOBILE and 20 or 22)
        hudLabel.BackgroundColor3 = Color3.fromRGB(0, 0, 0)
        hudLabel.BackgroundTransparency = 0.45
        hudLabel.TextColor3 = Color3.fromRGB(255, 255, 255)
        hudLabel.TextSize = IS_MOBILE and 11 or 14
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

-- POOL BEAM & DOT
local folder = Instance.new("Folder")
folder.Name   = "_zf"
folder.Parent = workspace.Terrain

local MAX_SEGS = 140
local MAX_DOTS = 70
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

-- Pocket rings persisten
local pocketRingParts = {}
local pocketRingState = {}
for i, pk in ipairs(Pockets) do
    local part = Instance.new("Part")
    part.Shape = Enum.PartType.Ball
    part.Material = Enum.Material.Neon
    part.Anchored = true
    part.CanCollide = false
    part.CastShadow = false
    part.Size = Vector3.new(pk[3] * 2, pk[3] * 2, pk[3] * 2)
    part.Color = C_RING
    part.Transparency = 1
    part.Position = Vector3.new(pk[1], 0.8, pk[2])
    part.Parent = folder
    pocketRingParts[i] = part
    pocketRingState[i] = { color = C_RING, pendingColor = nil, pendingSince = 0 }
end

local function updatePocketRings(view, activeColors, now)
    for i, pk in ipairs(Pockets) do
        local part = pocketRingParts[i]
        local state = pocketRingState[i]
        if part and state then
            local newColor = (activeColors and activeColors[i]) or C_RING
            local ok, wp = pcall(t2w, view, pk[1], pk[2])
            if ok and wp then part.Position = wp end
            if newColor ~= state.color then
                if state.pendingColor ~= newColor then
                    state.pendingColor = newColor
                    state.pendingSince = now
                elseif now - state.pendingSince >= POCKET_COMMIT_DELAY then
                    state.color = newColor
                    state.pendingColor = nil
                    part.Color = newColor
                end
            else
                state.pendingColor = nil
            end
            part.Transparency = (state.color == C_RING) and 0.45 or 0.25
        end
    end
end

local si, di, prevSi, prevDi = 0, 0, 0, 0

local function hideAll()
    for i = 1, MAX_SEGS do segs[i].beam.Enabled = false end
    for i = 1, MAX_DOTS do dots[i].Transparency = 1 end
    for i, part in ipairs(pocketRingParts) do
        if part then part.Transparency = 1 end
    end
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
    local dur = tEnd - k[1]
    local n = 1
    if not (k[6] == 0 and k[7] == 0) and dur > 0.04 then n = SLIDE_SAMPLES end
    local px, py = k[2], k[3]
    for s = 1, n do
        local x, y
        if s == n and endX then x, y = endX, endY
        else x, y = keyPos(k, k[1] + dur * s / n) end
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

    local firstId = res.First
    local firstColor = firstId and legal(firstId) or C_TARGET
    local isIllegal = (firstId ~= nil and firstColor == C_BAD)

    local potT = {}
    for _, p in ipairs(res.Pots or {}) do
        if potT[p.Ball] == nil then
            potT[p.Ball] = p.T
            if not isIllegal then
                if p.Ball ~= 0 then D.pockets[p.Pocket] = C_RING_A end
            end
        end
    end
    if not isIllegal then
        for _, p in ipairs(res.Pots or {}) do
            if p.Ball == 0 then D.pockets[p.Pocket] = C_BAD end
        end
    end

    local ids = {}
    for id in pairs(tracks) do ids[#ids + 1] = id end
    table.sort(ids)

    for _, id in ipairs(ids) do
        if not (isIllegal and id ~= 0) then
            local list = tracks[id]
            table.sort(list, function(a, b)
                if a[1] ~= b[1] then return a[1] < b[1] end
                return a[11] < b[11]
            end)
            local bounces, hitBall, moved = 0, false, false
            local tPot = potT[id]
            local lastX, lastY = list[1][2], list[1][3]

            if not isIllegal and id == firstId then
                outD[#outD + 1] = { list[1][2], list[1][3], firstColor, 0.85, 0.6 }
            end
            for i = 1, #list do
                local k = list[i]
                local imp = k[10]
                if imp < 0 then
                    bounces = bounces + 1
                elseif imp > 0 and id == 0 and not hitBall then
                    hitBall = true
                    outD[#outD + 1] = { k[2], k[3], isIllegal and C_BAD or C_CUE, Radius * 2, 0.5 }
                    if isIllegal then break end
                end
                if bounces > MAX_RAIL_BOUNCES then break end

                local color, width
                if id == 0 then
                    if isIllegal then
                        color, width = C_BAD, W_MAIN
                    elseif hitBall then
                        color, width = C_AFTER, W_AFTER
                    else
                        color, width = C_CUE, W_MAIN
                    end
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
            if moved and not tPot and not isIllegal then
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
    end
    return D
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

local function drawQuick(view, d)
    local ex, ey = d.pred.X or d.cueX, d.pred.Y or d.cueY
    useSeg(t2w(view, d.cueX, d.cueY), t2w(view, ex, ey), C_CUE, 0.05, W_MAIN)
    useDot(t2w(view, ex, ey), C_CUE, 0.3, 0.3)
end

-- Power live + smoothing + fallback minimal
local powerLabel, lastPowerFind = nil, -10
local livePct, peakPct, lastShotPower = 0, 0, nil

local powerHistory = {}
for i = 1, POWER_SMOOTH_WINDOW do powerHistory[i] = 0 end
local powerHistIdx = 1

local function findPowerLabel()
    local root = guiRoot()
    if not root then return nil end
    local pname = GC.Power or "Power"
    local best, bestScore = nil, 0
    for _, o in ipairs(root:GetDescendants()) do
        if o:IsA("TextLabel") or o:IsA("TextButton") then
            local t = o.Text
            if type(t) == "string" and t:match("^%s*%d+%s*%%%s*$") then
                local score = 1
                local cur = o
                while cur and cur ~= root do
                    if cur.Name == pname then score = 2; break end
                    cur = cur.Parent
                end
                if score > bestScore then best, bestScore = o, score end
            end
        end
    end
    return best
end

local function updatePower(now)
    if (not powerLabel or not powerLabel.Parent) and now - lastPowerFind > 1 then
        lastPowerFind = now
        powerLabel = findPowerLabel()
    end
    if not powerLabel then return end
    local ok, txt = pcall(function() return powerLabel.Text end)
    local pct = ok and tonumber(string.match(tostring(txt), "(%d+)")) or nil
    if not pct then return end
    if pct > 0 then
        livePct = pct
        if pct > peakPct then peakPct = pct end
    else
        if peakPct > 0 then lastShotPower = peakPct / 100; peakPct = 0 end
        livePct = 0
        for i = 1, POWER_SMOOTH_WINDOW do powerHistory[i] = 0 end
        powerHistIdx = 1
    end
end

local function effectivePower()
    if manualPower then return manualPower, "manual" end
    if livePct > 0 then
        powerHistory[powerHistIdx] = livePct
        powerHistIdx = (powerHistIdx % POWER_SMOOTH_WINDOW) + 1
        local sum, n = 0, 0
        for i = 1, POWER_SMOOTH_WINDOW do
            if powerHistory[i] and powerHistory[i] > 0 then
                sum = sum + powerHistory[i]
                n = n + 1
            end
        end
        local avg = (n > 0) and (sum / n) or livePct
        return avg / 100, "live"
    end
    if lastShotPower and lastShotPower >= MIN_FALLBACK_POWER then
        return lastShotPower, "tembakan terakhir"
    end
    return math.max(ASSUMED_POWER, MIN_FALLBACK_POWER), "tebakan"
end

-- SIMULASI
local simToken, runningSig, failedSig = 0, nil, nil
local good, goodSig, goodTime, drawnD = nil, nil, 0, nil
local lastRT, rtInterval, rtEma, rtHorizon, lastAdj = 0, RT_MIN_INTERVAL, 0, LINE_SECONDS, 0
local stats = { sims = 0, simFails = 0, quick = 0, redraws = 0, simMs = 0, maxMs = 0 }

local function simulate(map, dx, dy, power)
    if FAST_OK then
        local t0 = os.clock()
        local ok, res = pcall(FastSim.run, map,
            { DirX = dx, DirY = dy, Power = power, SpinX = SPIN_X, SpinY = SPIN_Y }, LINE_SECONDS)
        return ok, res, os.clock() - t0, LINE_SECONDS
    end
    local ok, res, took = runSync(map, dx, dy, rtHorizon, power)
    return ok, res, took, rtHorizon
end

local function computeSig(d, src, power, activeIds)
    local px = d.pred and (d.pred.X or d.pred.x)
    local py = d.pred and (d.pred.Y or d.pred.y)
    if type(px) ~= "number" or type(py) ~= "number" then return nil end
    local dx, dy = px - d.cueX, py - d.cueY
    local l = math.sqrt(dx * dx + dy * dy)
    if l < 1e-4 then return nil end
    dx, dy = dx / l, dy / l
    local h = 0
    if src then
        for id, b in pairs(src) do
            if type(id) == "number" and id >= 1 and id <= 15 then
                if (not activeIds) or activeIds[id] then
                    local x, y = readXY(b)
                    if x then h = h + (id + 1) * (x * 12.9898 + y * 78.233) end
                end
            end
        end
    end
    local sig = string.format("%.3f|%.3f|%.2f|%.2f|%.1f|%.2f|%.2f|%.2f|%s",
        dx, dy, d.cueX, d.cueY, h, power, SPIN_X, SPIN_Y, R.key)
    return sig, dx, dy
end

local function visualSame(a, b)
    if not a or not b then return false end
    if #a.segs ~= #b.segs or #a.dots ~= #b.dots then return false end
    for i = 1, #a.segs do
        local sa, sb = a.segs[i], b.segs[i]
        if math.abs(sa[1] - sb[1]) > BEAM_POS_TOLERANCE
           or math.abs(sa[2] - sb[2]) > BEAM_POS_TOLERANCE
           or math.abs(sa[3] - sb[3]) > BEAM_POS_TOLERANCE
           or math.abs(sa[4] - sb[4]) > BEAM_POS_TOLERANCE then
            return false
        end
        if sa[5] ~= sb[5] then return false end
        if math.abs((sa[6] or 0) - (sb[6] or 0)) > 0.05 then return false end
        if math.abs((sa[7] or 0) - (sb[7] or 0)) > 0.02 then return false end
    end
    for i = 1, #a.dots do
        local da, db = a.dots[i], b.dots[i]
        if math.abs(da[1] - db[1]) > BEAM_POS_TOLERANCE
           or math.abs(da[2] - db[2]) > BEAM_POS_TOLERANCE
           or da[3] ~= db[3] then
            return false
        end
    end
    return true
end

-- STATE + UPDATE
local lastData, guideOn = nil, false
local offSince = nil
local needNativeHide = false
local cueMatched, mismatchSince = false, nil
local active = true
local curSig, sigTime = nil, 0
local failSig = nil
local lastDetect = 0
local drawn = false
local sourceName = nil
local update

local origShow = TableView.ShowGuide
local origHide = TableView.HideGuide

TableView.ShowGuide = function(self, cueX, cueY, pred, myTurn, bad)
    local okR, r = pcall(origShow, self, cueX, cueY, pred, myTurn, bad)
    if not okR then r = nil end

    pcall(function()
        if active and myTurn and pred then
            local viewChanged = (lastData ~= nil) and (lastData.view ~= self)
            local prev = lastData
            if not prev or prev.view ~= self or (prev.cueX - cueX) ^ 2 + (prev.cueY - cueY) ^ 2 > 1e-4 then
                cueMatched, mismatchSince = false, nil
            end
            lastData = { view = self, cueX = cueX, cueY = cueY, pred = pred }
            guideOn = true
            offSince = nil
            needNativeHide = true

            if viewChanged then
                capturedBalls = nil
                capturedPrimary = false
                tableStateByView = {}
                scannedBallsByView = {}
                lastScanByView = {}
                liveBalls = nil
                liveActiveIds = nil
                good, goodSig, drawnD, curSig, failSig = nil, nil, nil, nil, nil
            end

            if update then
                pcall(update, os.clock())
            end
        else
            if active and lastData and lastData.view == self then
                offSince = offSince or os.clock()
            end
        end
    end)
    return r
end

TableView.HideGuide = function(self, ...)
    if not active then
        local ok, r = pcall(origHide, self, ...)
        return r
    end
    pcall(function()
        if lastData and lastData.view == self then
            offSince = offSince or os.clock()
        end
    end)
    return
end

local function cleanup()
    if drawn then hideAll(); drawn = false end
    if needNativeHide and lastData then
        needNativeHide = false
        pcall(origHide, lastData.view)
    end
    setHud(false)
    good, goodSig, drawnD, curSig, failSig = nil, nil, nil, nil, nil
    simToken = simToken + 1
    runningSig = nil
end

update = function(now)
    if not active then return end

    if guideOn and offSince and now - offSince > HIDE_GRACE then
        guideOn = false
    end
    if not guideOn or not lastData then
        cleanup()
        return
    end

    local d = lastData
    local src, srcName2, consistent, activeIds = currentBallSource(d.view, d.cueX, d.cueY, now)
    if srcName2 ~= sourceName then
        sourceName = srcName2
    end

    do
        local cx, cy = readXY(src and src[0])
        if cx then
            local dd = (cx - d.cueX) ^ 2 + (cy - d.cueY) ^ 2
            if dd < 0.0025 then
                cueMatched, mismatchSince = true, nil
            elseif cueMatched and dd > 0.09 then
                mismatchSince = mismatchSince or now
                if now - mismatchSince > 0.3 then
                    guideOn = false
                    cleanup()
                    return
                end
            else
                mismatchSince = nil
            end
        end
    end

    if now - lastDetect >= DETECT_INTERVAL then
        lastDetect = now
        if consistent then
            local ok, err = pcall(updateRules, src)
        end
    end

    updatePower(now)
    local power, psrc = effectivePower()
    power = math.floor(power * 100 + 0.5) / 100
    curPower, curPowerSrc = power, psrc
    setHud(true)

    local sig, dx, dy = computeSig(d, src, power, activeIds)
    if not sig then return end

    if sig ~= curSig then
        curSig, sigTime = sig, now
        simToken = simToken + 1
        runningSig = nil
    end

    if FAST_OK or CAN_MUTATE then
        if goodSig ~= sig and failSig ~= sig and now - lastRT >= rtInterval then
            lastRT = now
            local map = snapshot(src, d.cueX, d.cueY, d.pred, activeIds)
            local ok, res, took, horizon = simulate(map, dx, dy, power)
            stats.sims = stats.sims + 1
            stats.simMs = stats.simMs + took * 1000
            if took * 1000 > stats.maxMs then stats.maxMs = took * 1000 end
            if ok and type(res) == "table" then
                local truncated = (res.Time or 0) >= horizon - 0.02
                local ok2, D = pcall(buildDraw, res, makeCtx(map), truncated)
                if ok2 then
                    good, goodSig, goodTime = D, sig, now
                else
                    failSig = sig
                end
            else
                failSig = sig
                stats.simFails = stats.simFails + 1
            end
            rtEma = (rtEma == 0) and took or (rtEma * 0.7 + took * 0.3)
            rtInterval = math.clamp(rtEma / RT_CPU_SHARE, RT_MIN_INTERVAL, 0.25)
        end
    end

    if good and goodSig ~= sig and (failSig == sig or failedSig == sig) and now - goodTime > 0.5 then
        good, drawnD = nil, nil
    end

    if good then
        if good ~= drawnD then
            if not visualSame(good, drawnD) then
                beginFrame()
                local ok, err = pcall(function() drawPaths(d.view, good) end)
                endFrame()
                drawn = true
                stats.redraws = stats.redraws + 1
                if ok then drawnD = good else drawnD = nil end
            else
                drawnD = good
            end
        end
    else
        stats.quick = stats.quick + 1
        beginFrame()
        local ok, err = pcall(function() drawQuick(d.view, d) end)
        endFrame()
        drawn, drawnD = true, nil
    end

    updatePocketRings(d.view, good and good.pockets, now)
end

local frameConn = RunService.RenderStepped:Connect(function()
    pcall(function()
        if not active then return end
        pcall(update, os.clock())
    end)
end)

-- GUI
local parentGui = (gethui and gethui()) or LocalPlayer:FindFirstChildOfClass("PlayerGui")
local connections = {}

local function createGui()
    local old = parentGui:FindFirstChild("_zg")
    if old then old:Destroy() end
    local gui = Instance.new("ScreenGui")
    gui.Name = "_zg"
    gui.ResetOnSpawn = false
    gui.IgnoreGuiInset = true
    gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
    gui.DisplayOrder = 100
    gui.Parent = parentGui

    local main = Instance.new("Frame")
    main.Name = "Main"
    main.Size = UDim2.fromOffset(270, 160)
    main.Position = IS_MOBILE and UDim2.new(0, 12, 0, 66) or UDim2.new(0, 20, 0, 20)
    main.BackgroundColor3 = Color3.fromRGB(25, 25, 30)
    main.BackgroundTransparency = 0.08
    main.BorderSizePixel = 0
    main.Active = true
    main.Draggable = true
    main.Parent = gui
    Instance.new("UICorner", main).CornerRadius = UDim.new(0, 10)
    local stroke = Instance.new("UIStroke", main)
    stroke.Color = Color3.fromRGB(0, 255, 255)
    stroke.Thickness = 1
    stroke.Transparency = 0.5

    -- ⭐ Auto-scale panel sesuai ukuran layar (mobile kecil = lebih kompak)
    do
        local ms = Instance.new("UIScale", main)
        local cam = workspace.CurrentCamera
        local function recalc()
            if not cam then return end
            local vp = cam.ViewportSize
            local s = math.min(vp.X, vp.Y)
            if s < 450 then ms.Scale = 0.62          -- HP kecil
            elseif s < 650 then ms.Scale = 0.72      -- HP standar
            elseif s < 900 then ms.Scale = 0.85      -- tablet
            else ms.Scale = 1 end                    -- PC
        end
        recalc()
        if cam then
            connections[#connections + 1] =
                cam:GetPropertyChangedSignal("ViewportSize"):Connect(recalc)
        end
    end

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
    minBtn.Text = "—"
    minBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
    minBtn.Font = Enum.Font.GothamBold
    minBtn.TextSize = 16
    minBtn.Parent = main
    Instance.new("UICorner", minBtn).CornerRadius = UDim.new(0, 6)

    local closeBtn = Instance.new("TextButton")
    closeBtn.Size = UDim2.fromOffset(28, 28)
    closeBtn.Position = UDim2.new(1, -32, 0, 2)
    closeBtn.BackgroundColor3 = Color3.fromRGB(180, 50, 50)
    closeBtn.Text = "×"
    closeBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
    closeBtn.Font = Enum.Font.GothamBold
    closeBtn.TextSize = 18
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
    status.Size = UDim2.new(1, -20, 0, 28)
    status.Position = UDim2.fromOffset(10, 104)
    status.BackgroundTransparency = 1
    status.Text = "Status: ON • Anti-Kedip"
    status.TextColor3 = Color3.fromRGB(200, 200, 200)
    status.TextSize = 13
    status.Font = Enum.Font.Gotham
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

    return { gui = gui, main = main, toggle = toggle, status = status,
             minBtn = minBtn, closeBtn = closeBtn, restore = restore }
end

local UI = createGui()

local function setEnabled(on)
    active = on
    applyViewHide(on)
    if not on then
        hideAll()
        drawn = false
        if lastData then pcall(origHide, lastData.view) end
    end
    UI.toggle.Text = on and "ON" or "OFF"
    UI.toggle.BackgroundColor3 = on and Color3.fromRGB(40, 150, 90) or Color3.fromRGB(45, 45, 55)
    UI.status.Text = on and "Status: ON • Anti-Kedip" or "Status: OFF"
end

local function setMinimized(min)
    UI.toggle.Visible = not min
    UI.status.Visible = not min
    UI.restore.Visible = min
    UI.main.Size = min and UDim2.fromOffset(270, 84) or UDim2.fromOffset(270, 160)
end

UI.toggle.MouseButton1Click:Connect(function()
    pcall(function() setEnabled(not active) end)
end)
UI.minBtn.MouseButton1Click:Connect(function()
    pcall(function() setMinimized(true) end)
end)
UI.restore.MouseButton1Click:Connect(function()
    pcall(function() setMinimized(false) end)
end)

UI.closeBtn.MouseButton1Click:Connect(function()
    pcall(function()
        setEnabled(false)
        if hudGui then hudGui:Destroy() end
        UI.gui:Destroy()
        for _, conn in ipairs(connections) do conn:Disconnect() end
    end)
end)

connections[#connections + 1] = UserInputService.InputBegan:Connect(function(input, gameProcessed)
    pcall(function()
        if gameProcessed then return end
        if input.KeyCode == Enum.KeyCode.RightShift then setEnabled(not active) end
    end)
end)

setEnabled(true)
setMinimized(false)

-- ══════════════════════════════════════════════════════
-- API (obfuscated single entry)
-- ══════════════════════════════════════════════════════
_G._z = {
    p = function(p) ASSUMED_POWER = math.clamp(p or 0.5, 0, 1) end,
    L = function(p) if type(p) == "number" then manualPower = math.clamp(p, 0, 1) else manualPower = nil end end,
    s = function(x, y) SPIN_X = math.clamp(x or 0, -1, 1); SPIN_Y = math.clamp(y or 0, -1, 1) end,
    m = function(m) if m == 8 or m == 9 then manualMode = m else manualMode = nil end end,
    g = function(g)
        local s = string.lower(tostring(g or ""))
        if s == "solid" or s == "kecil" or s == "penuh" then manualGroup = "Solid"
        elseif s == "stripe" or s == "besar" or s == "belang" then manualGroup = "Stripe"
        elseif s == "open" or s == "bebas" then manualGroup = "Open"
        else manualGroup = nil end
    end,
    i = function()
        print("[Line] source=" .. tostring(sourceName) .. " | active=" .. tostring(active) .. " | guideOn=" .. tostring(guideOn))
        print("   myTableId=" .. tostring(myTableId) .. " | liveBalls=" .. (liveBalls and "ada" or "nil"))
        print("   simulasi=" .. (FAST_OK and "CEPAT" or "ASLI") .. " | interval=" .. string.format("%.0fms", rtInterval * 1000))
        print("   stats: sims=" .. stats.sims .. " fails=" .. stats.simFails .. " redraws=" .. stats.redraws .. " quick=" .. stats.quick)
    end,
    r = function()
        print("[Line] MODE=" .. (R.mode == 9 and "9-BALL" or "8-BALL") .. " (" .. R.modeSrc .. ") | GRUP=" .. R.group .. " (" .. R.groupSrc .. ") | bola=" .. R.count)
    end,
    S = function() return stats end,
    o = function() return active end,
    x = function()
        active = false
        applyViewHide(false)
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
        for _, p in ipairs(pocketRingParts) do pcall(function() p:Destroy() end) end
        pcall(function() folder:Destroy() end)
        pcall(function() if hudGui then hudGui:Destroy() end end)
        pcall(function() if UI.gui then UI.gui:Destroy() end end)
        print("[Line] Stopped.")
    end,
}
