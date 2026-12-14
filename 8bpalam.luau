--[[
    BILLIARD EXTENDED LINE v17  —  SIMULASI PERSIS GAME, ANTI-KEDIP, POWER LIVE

    ✅ Prediksi memakai fisika game yang sama (port Physics.Simulate yang DIVALIDASI saat
       startup terhadap Physics.Simulate asli; hasil identik). 2x lebih ringan, jadi dihitung
       SETIAP frame, di frame yang sama dengan garis bawaan game -> tidak tertinggal.
    ✅ POWER LIVE: dibaca dari label persen di bar TEMBAK. Saat kamu menarik/menahan power,
       garis berubah mengikuti power sebenarnya (pantulan 2-3x jadi sesuai). Saat power 0,
       dipakai power tembakan TERAKHIR kamu (auto-kalibrasi).
    ✅ ANTI-KEDIP: garis lama tetap tampil sampai garis baru siap, urutan beam stabil, panjang
       prediksi konstan, gambar ulang hanya saat hasil berubah, semua sinyal "sembunyi" diberi
       toleransi, sumber posisi bola tidak berpindah-pindah.
    ✅ Deteksi mode 8-BALL / 9-BALL dan grup KECIL (penuh 1-7) / BESAR (belang 9-15)
    ✅ Warna bola pertama yang kena:  HIJAU = sah,  MERAH = pelanggaran

    ⚙️ KONTROL
       _G.SetAssumedPower(0.5)        -- power cadangan bila power live & tembakan terakhir belum ada
       _G.LockPower(0.7) / (nil)      -- kunci power tetap / lepas (auto)
       _G.SetSpin(0, 0)               -- x sisi, y (+follow / -draw)
       _G.SetMode(8) / (9) / (nil)    -- paksa mode, nil = auto
       _G.SetGroup("kecil"|"besar"|"bebas"|nil)  -- paksa grup, nil = auto
       _G.LineRules()  -- hasil deteksi mode/grup + sumbernya
       _G.LineGui()    -- teks GUI game (kirim ke saya kalau deteksi meleset)
       _G.LineInfo()   -- status simulasi, power, sumber posisi bola
       _G.StopLine()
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
-- ⚙️  TUNABLE
-- ══════════════════════════════════════════════════════
local ASSUMED_POWER    = 0.5   -- power cadangan (0..1) bila power live & tembakan terakhir belum diketahui
local SPIN_X, SPIN_Y   = 0, 0  -- spin (-1..1), tidak terbaca otomatis -> atur manual
local LINE_SECONDS     = 8.0   -- batas panjang prediksi (detik gerak bola) — KONSTAN
local RT_MIN_INTERVAL  = 0.016 -- simulasi paling cepat tiap frame
local RT_CPU_SHARE     = 0.25  -- batas porsi CPU untuk simulasi (menentukan interval)
local HIDE_GRACE       = 0.25  -- toleransi sebelum garis disembunyikan
local DEBOUNCE         = 0.06  -- hanya dipakai jika tidak ada simulasi sinkron
local DETECT_INTERVAL  = 0.5   -- seberapa sering deteksi mode/grup
local SHOW_HUD         = true  -- label hasil deteksi di layar
local MAX_RAIL_BOUNCES = 6
local SLIDE_SAMPLES    = 4
-- ══════════════════════════════════════════════════════

local CFG       = BilliardConfig.Physics
local RollDrag  = CFG.RollDrag
local u146      = CFG.RollFriction / CFG.RollDrag
local Radius    = Physics.Radius
local Pockets   = Physics.Pockets

local origSimulate = Physics.Simulate
assert(type(origSimulate) == "function", "[Line v17] Physics.Simulate tidak ditemukan")

-- Simulasi realtime: SINKRON (tanpa Yield) dengan MaxTime dipendekkan sementara.
-- Sinkron = tidak ada script lain yang jalan di antara set & restore.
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
-- FAST SIM: port setia Physics.Simulate (algoritma & urutan operasi identik),
-- tapi hanya memproses bola yang BERGERAK + kuliing pasangan tabrakan.
-- Hasil divalidasi terhadap Physics.Simulate asli saat startup (self-check).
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

    -- state per bola (indeks 0..15)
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
                    -- dekat/lewat waktu berhenti: hitung persis seperti aslinya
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

            -- 1) maju ke waktu t: event slide->roll / berhenti, lalu sampling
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

            -- 2) kantong / keluar meja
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

            -- 3) rail & jaw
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

            -- 4) tabrakan bola: hanya pasangan yang melibatkan bola bergerak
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
                    -- urutan kandidat harus identik dengan Simulate asli: (p,q) menaik, lalu table.sort
                    -- dengan pembanding yang sama (hasil seri deterministik untuk input yang sama)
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

        -- bola yang masih bergerak saat batas waktu: dibekukan di posisi saat itu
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

        -- pemisahan overlap akhir (sama dengan Simulate asli)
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

-- ══════════════════════════════════════════════════════
-- SELF-CHECK: simulasi cepat harus IDENTIK dengan Physics.Simulate asli.
-- Kalau tidak (mis. game di-update), otomatis pakai simulasi asli (lebih berat).
-- ══════════════════════════════════════════════════════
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
    if FAST_OK then
        print("[Line v17] simulasi cepat: OK (identik dengan Physics.Simulate asli)")
    else
        warn("[Line v17] simulasi cepat TIDAK cocok (" .. tostring(FAST_WHY) .. ") -> memakai Physics.Simulate asli (lebih berat)")
    end
end

local manualPower = nil
local curPower, curPowerSrc = ASSUMED_POWER, "tebakan"

local manualMode, manualGroup = nil, nil

_G.SetAssumedPower = function(p)
    ASSUMED_POWER = math.clamp(p or 0.5, 0, 1)
    print(string.format("[Line v17] Power cadangan=%.2f", ASSUMED_POWER))
end

_G.LockPower = function(p)
    if type(p) == "number" then manualPower = math.clamp(p, 0, 1) else manualPower = nil end
    print("[Line v17] Power dikunci:", manualPower and string.format("%.2f", manualPower) or "AUTO (live)")
end

_G.SetSpin = function(x, y)
    SPIN_X = math.clamp(x or 0, -1, 1)
    SPIN_Y = math.clamp(y or 0, -1, 1)
    print(string.format("[Line v17] Spin x=%.2f y=%.2f", SPIN_X, SPIN_Y))
end

_G.SetMode = function(m)
    if m == 8 or m == 9 then manualMode = m else manualMode = nil end
    print("[Line v17] Mode manual:", tostring(manualMode or "AUTO"))
end

_G.SetGroup = function(g)
    local s = string.lower(tostring(g or ""))
    if s == "solid" or s == "kecil" or s == "penuh" then manualGroup = "Solid"
    elseif s == "stripe" or s == "besar" or s == "belang" then manualGroup = "Stripe"
    elseif s == "open" or s == "bebas" then manualGroup = "Open"
    else manualGroup = nil end
    print("[Line v17] Grup manual:", tostring(manualGroup or "AUTO"))
end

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
    if msg ~= lastWarn then lastWarn = msg; warn("[Line v17] " .. msg) end
end

-- ══════════════════════════════════════════════════════
-- SUMBER POSISI BOLA
--   1) hook Physics.Predict/IsFree/... (tabel bola yang dipakai game sendiri)
--   2) state dari method TableView (Render/Update/...)
--   3) scan isi instance TableView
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
local capturedPrimary = false -- sudah pernah menangkap dari Physics.Predict?

for _, name in ipairs({ "Predict", "IsFree", "NearestFree", "FreeSpot" }) do
    local f = Physics[name]
    if type(f) == "function" then
        local primary = (name == "Predict")
        local ok = pcall(function()
            Physics[name] = function(balls, ...)
                -- Predict = fungsi bidik, sumber paling stabil. Lainnya hanya dipakai bila Predict belum pernah terlihat
                -- (mencegah tabel bola berpindah-pindah antar sumber -> garis kedip)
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
    -- jaring pengaman: bola yang ditunjuk game tapi tidak terbaca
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
-- DETEKSI MODE (8/9-ball) & GRUP (kecil/besar)
--   Mode : manual > teks GUI game > susunan bola di meja > default 8
--   Grup : manual > teks GUI game (callout "dapat bola" / kartu pemain) > bebas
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

-- "%s dapat bola %s" -> pola Lua "^(.-) DAPAT BOLA (.-)$"  (literal di-uppercase)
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

-- cari grup di "kartu pemain" (naik maks 4 level dari label nama kita)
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
        if n >= 2 then return nil end -- terlalu tinggi: kartu lawan ikut terbaca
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

    -- rak baru: reset ingatan grup/mode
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

-- konteks aturan dibekukan saat simulasi dimulai
local function makeCtx(map)
    local set, count = {}, 0
    for id = 1, 15 do if map[id] then set[id] = true; count = count + 1 end end
    return { mode = R.mode, group = R.group, set = set, count = count }
end

-- warna bola pertama yang kena: hijau = sah, merah = pelanggaran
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
    local pw = string.format("PWR %d%%%s", math.floor(curPower * 100 + 0.5), (curPowerSrc == "live" or curPowerSrc == "manual") and "" or "*")
    return head .. "  •  " .. body .. "  •  " .. pw
end

-- ══════════════════════════════════════════════════════
-- HUD kecil (hasil deteksi)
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
        hudLabel.Size = UDim2.new(0, 410, 0, 22)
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
-- DECODE HASIL SIMULASI (format sama dengan emit() di Physics.Simulate)
--   Keys = flat, 11 angka per record:
--   [id, t, x, y, vx, vy, ax, ay, spinX, spinY, impuls]
--   ax,ay = 0  -> menggelinding (lurus)  | ax,ay != 0 -> slide (parabola)
--   impuls > 0 -> tabrakan bola | impuls < 0 -> pantulan rail/jaw | 0 -> ganti fase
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
    local dur = tEnd - k[1]
    local n = 1
    if not (k[6] == 0 and k[7] == 0) and dur > 0.04 then
        n = SLIDE_SAMPLES -- jumlah potongan konstan untuk slide -> jumlah beam tidak naik-turun antar frame
    end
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
        if p.Ball == 0 then D.pockets[p.Pocket] = C_BAD end -- scratch menimpa warna lain
    end

    local firstId = res.First
    local firstColor = firstId and legal(firstId) or C_OBJ

    local ids = {}
    for id in pairs(tracks) do ids[#ids + 1] = id end
    table.sort(ids) -- urutan tetap: bola 0 dulu -> indeks beam stabil antar frame

    for _, id in ipairs(ids) do
        local list = tracks[id]
        table.sort(list, function(a, b)
            if a[1] ~= b[1] then return a[1] < b[1] end
            return a[11] < b[11]
        end)

        local bounces, hitBall, moved = 0, false, false
        local tPot = potT[id]
        local lastX, lastY = list[1][2], list[1][3]

        if id == firstId then
            outD[#outD + 1] = { list[1][2], list[1][3], firstColor, 0.85, 0.6 } -- sorot bola target
        end

        for i = 1, #list do
            local k = list[i]
            local imp = k[10]

            if imp < 0 then
                bounces = bounces + 1
            elseif imp > 0 and id == 0 and not hitBall then
                hitBall = true
                outD[#outD + 1] = { k[2], k[3], C_CUE, Radius * 2, 0.5 } -- bola putih saat kontak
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

        -- penanda ujung jalur: SELALU digambar (terpotong horizon -> lebih pudar) supaya tidak muncul/hilang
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

local function drawQuick(view, d)
    -- hanya sebelum hasil simulasi PERTAMA tersedia
    local ex, ey = d.pred.X or d.cueX, d.pred.Y or d.cueY
    useSeg(t2w(view, d.cueX, d.cueY), t2w(view, ex, ey), C_CUE, 0.05, W_MAIN)
    useDot(t2w(view, ex, ey), C_CUE, 0.3, 0.3)
end

-- ══════════════════════════════════════════════════════
-- POWER LIVE: baca label persen ("NN%") di bar TEMBAK + ingat power tembakan terakhir
-- ══════════════════════════════════════════════════════
local powerLabel, lastPowerFind = nil, -10
local livePct, peakPct, lastShotPower = 0, 0, nil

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
        local found = findPowerLabel()
        if found and found ~= powerLabel then
            local path = found.Name
            pcall(function() path = found:GetFullName() end)
            print("[Line v17] label power ditemukan: " .. path .. " = " .. tostring(found.Text))
        end
        powerLabel = found
    end
    if not powerLabel then return end
    local ok, txt = pcall(function() return powerLabel.Text end)
    local pct = ok and tonumber(string.match(tostring(txt), "(%d+)")) or nil
    if not pct then return end
    if pct > 0 then
        livePct = pct
        if pct > peakPct then peakPct = pct end
    else
        if peakPct > 0 then lastShotPower = peakPct / 100; peakPct = 0 end -- baru dilepas: ingat power tembakan itu
        livePct = 0
    end
end

local function effectivePower()
    if manualPower then return manualPower, "manual" end
    if livePct > 0 then return livePct / 100, "live" end
    if lastShotPower then return lastShotPower, "tembakan terakhir" end
    return ASSUMED_POWER, "tebakan"
end

-- ══════════════════════════════════════════════════════
-- SIMULASI
-- ══════════════════════════════════════════════════════
local simToken, runningSig, failedSig = 0, nil, nil
local good, goodSig, goodTime, drawnD = nil, nil, 0, nil
local lastRT, rtInterval, rtEma, rtHorizon, lastAdj = 0, RT_MIN_INTERVAL, 0, LINE_SECONDS, 0
local stats = { sims = 0, simFails = 0, quick = 0, redraws = 0, simMs = 0, maxMs = 0 } -- diagnostik

-- ok, hasil, waktu CPU, horizon yang dipakai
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

-- cadangan terakhir (tanpa simulasi sinkron): simulasi asli async, garis lama tetap tampil sampai siap
local function startSim(sig, d, srcTbl, dx, dy, power)
    local map = snapshot(srcTbl, d.cueX, d.cueY, d.pred)
    local ctx = makeCtx(map)
    local token = simToken
    runningSig = sig

    task.spawn(function()
        local params = {
            DirX = dx, DirY = dy,
            Power = power, SpinX = SPIN_X, SpinY = SPIN_Y,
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

local function computeSig(d, src, power)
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
        dx, dy, d.cueX, d.cueY, h, power, SPIN_X, SPIN_Y, R.key)
    return sig, dx, dy
end

-- ══════════════════════════════════════════════════════
-- STATE GUIDE + UPDATE
--   Garis kita MENGIKUTI status guide bawaan. Semua sinyal "mati" (HideGuide,
--   ShowGuide giliran lawan / tanpa pred) diberi toleransi HIDE_GRACE; satu sinyal
--   "hidup" membatalkannya. Tanpa timeout -> saat diam garis tetap tampil.
--   update() dijalankan DI DALAM hook ShowGuide (frame yang sama dengan garis bawaan,
--   jadi tidak tertinggal) dan juga tiap RenderStepped (untuk idle/sembunyi).
-- ══════════════════════════════════════════════════════
local lastData, guideOn = nil, false
local offSince = nil
local needNativeHide = false
local cueMatched, mismatchSince = false, nil
local active = true
local curSig, sigTime = nil, 0
local failSig = nil
local lastDetect = 0
local drawn = false
local update -- forward

local origShow = TableView.ShowGuide
local origHide = TableView.HideGuide

TableView.ShowGuide = function(self, cueX, cueY, pred, myTurn, bad)
    local r = origShow(self, cueX, cueY, pred, myTurn, bad)
    if myTurn and pred then
        local prev = lastData
        if not prev or (prev.cueX - cueX) ^ 2 + (prev.cueY - cueY) ^ 2 > 1e-4 then
            cueMatched, mismatchSince = false, nil
        end
        lastData = { view = self, cueX = cueX, cueY = cueY, pred = pred }
        guideOn = true
        offSince = nil
        needNativeHide = true
        if active and update then
            local ok, err = pcall(update, os.clock())
            if not ok then warnOnce("update: " .. tostring(err)) end
        end
    else
        offSince = offSince or os.clock()
    end
    return r
end

TableView.HideGuide = function(self, ...)
    offSince = offSince or os.clock()
    return -- penyembunyian ditunda di loop supaya tidak berkedip
end

local function cleanup()
    if drawn then hideAll(); drawn = false end
    if needNativeHide and lastData then
        needNativeHide = false
        pcall(origHide, lastData.view) -- bersihkan guide bawaan game
    end
    setHud(false)
    good, goodSig, drawnD, curSig, failSig = nil, nil, nil, nil, nil
    simToken = simToken + 1
    runningSig = nil
end

update = function(now)
    if guideOn and offSince and now - offSince > HIDE_GRACE then
        guideOn = false
    end
    if not guideOn or not lastData then
        cleanup()
        return
    end

    local d = lastData
    local src, srcName = currentBallSource(d.view, now)
    if srcName ~= sourceName then
        sourceName = srcName
        if srcName then
            print("[Line v17] sumber posisi bola: " .. srcName)
        else
            warn("[Line v17] posisi bola TIDAK terbaca -> pantulan ke bola tidak ikut. Jalankan _G.LineInfo()")
        end
    end

    -- cadangan: kalau game tidak memanggil HideGuide saat menembak, deteksi dari bola putih yang bergerak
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

    -- deteksi mode & grup (berkala)
    if now - lastDetect >= DETECT_INTERVAL then
        lastDetect = now
        local ok, err = pcall(updateRules, src)
        if not ok then warnOnce("deteksi aturan gagal: " .. tostring(err)) end
    end

    -- power live (dibaca tiap frame; murah)
    updatePower(now)
    local power, psrc = effectivePower()
    power = math.floor(power * 100 + 0.5) / 100
    curPower, curPowerSrc = power, psrc
    setHud(true)

    local sig, dx, dy = computeSig(d, src, power)
    if not sig then return end

    if sig ~= curSig then
        curSig, sigTime = sig, now
        simToken = simToken + 1 -- batalkan simulasi async lama
        runningSig = nil
    end

    -- SIMULASI. Hasil lama tetap ditampilkan sampai hasil baru siap -> tidak ada kedip.
    if FAST_OK or CAN_MUTATE then
        if goodSig ~= sig and failSig ~= sig and now - lastRT >= rtInterval then
            lastRT = now
            local map = snapshot(src, d.cueX, d.cueY, d.pred)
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
                    warnOnce("buildDraw gagal: " .. tostring(D))
                end
            else
                failSig = sig
                stats.simFails = stats.simFails + 1
                warnOnce("Simulasi gagal: " .. tostring(res))
            end
            -- laju simulasi menyesuaikan CPU lewat INTERVAL
            rtEma = (rtEma == 0) and took or (rtEma * 0.7 + took * 0.3)
            rtInterval = math.clamp(rtEma / RT_CPU_SHARE, RT_MIN_INTERVAL, 0.25)
            if not FAST_OK then -- hanya simulasi asli (berat) yang boleh memendekkan horizon
                if rtEma > 0.02 and now - lastAdj > 1.5 and rtHorizon > 1.2 then
                    rtHorizon = math.max(1.2, rtHorizon * 0.85); lastAdj = now
                elseif rtEma < 0.004 and now - lastAdj > 3 and rtHorizon < LINE_SECONDS then
                    rtHorizon = math.min(LINE_SECONDS, rtHorizon * 1.1); lastAdj = now
                end
            end
        end
    else
        if goodSig ~= sig and runningSig ~= sig and failedSig ~= sig and (now - sigTime) >= DEBOUNCE then
            startSim(sig, d, src, dx, dy, power)
        end
    end

    -- gagal terus-menerus > 0.5 dtk -> jangan pertahankan garis basi
    if good and goodSig ~= sig and (failSig == sig or failedSig == sig) and now - goodTime > 0.5 then
        good, drawnD = nil, nil
    end

    -- GAMBAR: hanya saat hasil berubah
    if good then
        if good ~= drawnD then
            beginFrame()
            local ok, err = pcall(function()
                drawRings(d.view, good.pockets)
                drawPaths(d.view, good)
            end)
            endFrame()
            drawn = true
            stats.redraws = stats.redraws + 1
            if ok then drawnD = good else drawnD = nil; warnOnce(err) end
        end
    else
        stats.quick = stats.quick + 1
        beginFrame()
        local ok, err = pcall(function()
            drawRings(d.view, nil)
            drawQuick(d.view, d)
        end)
        endFrame()
        drawn, drawnD = true, nil
        if not ok then warnOnce(err) end
    end
end

local frameConn = RunService.RenderStepped:Connect(function()
    if not active then return end
    local ok, err = pcall(update, os.clock())
    if not ok then warnOnce("update: " .. tostring(err)) end
end)

-- ══════════════════════════════════════════════════════
-- DEBUG
-- ══════════════════════════════════════════════════════
_G.LineRules = function()
    print(string.format("[Line v17] MODE=%s (sumber: %s) | GRUP=%s (sumber: %s) | bola di meja=%d",
        R.mode == 9 and "9-BALL" or "8-BALL", R.modeSrc, R.group, R.groupSrc, R.count))
    print(string.format("   guiMode=%s guiGroup=%s inferMode=%s manualMode=%s manualGroup=%s",
        tostring(guiMode), tostring(guiGroup), tostring(inferMode), tostring(manualMode), tostring(manualGroup)))
end

_G.LineGui = function()
    local root = guiRoot()
    if not root then print("[Line v17] GUI Billiard tidak ditemukan (PlayerGui." .. tostring(GC.ScreenGui) .. "." .. tostring(GC.Root) .. ")"); return end
    print("[Line v17] teks GUI yang sedang terlihat:")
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
    print(string.format("[Line v17] sumber bola=%s (%d bola) | hook Physics={%s}", tostring(sourceName), count, table.concat(names, ",")))
    print(string.format("   simulasi=%s (%s) | interval=%.0fms | power=%.2f (%s) live=%d%% terakhir=%s | spin=(%.2f,%.2f)",
        FAST_OK and "CEPAT" or "ASLI", tostring(FAST_WHY), rtInterval * 1000, curPower, curPowerSrc, livePct,
        lastShotPower and string.format("%.2f", lastShotPower) or "-", SPIN_X, SPIN_Y))
    print(string.format("   statistik: simulasi=%d (gagal %d) rata2=%.2fms maks=%.2fms | gambar ulang=%d | frame garis-cepat=%d",
        stats.sims, stats.simFails, stats.sims > 0 and stats.simMs / stats.sims or 0, stats.maxMs, stats.redraws, stats.quick))
    print(string.format("   label power=%s", powerLabel and (powerLabel.Name .. " = " .. tostring(powerLabel.Text)) or "TIDAK DITEMUKAN (jalankan _G.LineGui())"))
    if lastData then
        print("[Line v17] field TableView (instance):")
        for k, v in pairs(lastData.view) do
            local str = tostring(v)
            if #str > 60 then str = str:sub(1, 60) .. "..." end
            print(string.format("   %s [%s] = %s", tostring(k), type(v), str))
        end
    end
end

_G.LineStats = function() return stats end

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
    print("[Line v17] Stopped.")
end

print(string.format("[Line v17] Ready. Power=%.2f | _G.LineRules() untuk cek deteksi mode/grup", ASSUMED_POWER))
