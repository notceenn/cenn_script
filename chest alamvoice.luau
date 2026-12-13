--[[
    CHESS ASSISTANT v3 — ENGINE MANDIRI
    Engine baru (tidak lagi memakai Rules.Legal/Make/Unmake milik game):
    - Move generator + make/unmake sendiri, diverifikasi dengan perft
    - Zobrist hash inkremental, evaluasi inkremental (PeSTO) + struktur pion,
      pion lolos, mobilitas, pasangan gajah, benteng di file terbuka,
      keamanan raja (perisai pion + serangan ke zona raja), mop-up endgame
    - Iterative deepening + aspiration window + PVS
    - Transposition table 131k slot, killer, history (dengan malus)
    - Null move (aman zugzwang), reverse futility, futility, late move
      pruning, late move reduction, check extension, mate distance pruning
    - Quiescence + delta pruning + deteksi skak
    - Deteksi remis: pengulangan, 50 langkah, materi tidak cukup
    - SEE (pertukaran bidak akurat), countermove, TT 262k, manajemen waktu adaptif
    - Berpikir di waktu lawan (pondering) pada mode Seimbang/Maks
    - Opening book (dibangun ulang dengan engine sendiri, transposisi otomatis)
    - Pencarian berbasis WAKTU & dipotong per-frame (slice) agar tidak lag
    - Pengiriman langkah dengan verifikasi + retry otomatis
]]

-- ══════════════════════════════════════════════════════
-- ENGINE (mandiri, tidak bergantung pada modul Rules game)
-- Papan 1..64 : a1=1 ... h1=8, a2=9 ... h8=64  (sama dengan index game)
-- Bidak: 1=P 2=N 3=B 4=R 5=Q 6=K (putih), +8 untuk hitam. 0 = kosong
-- Sisi : 1 = putih, 2 = hitam
-- ══════════════════════════════════════════════════════
-- ENGINE BEGIN
local Engine = (function()
local E = {}

local create = table.create or function(n, v)
    local t = {}
    for i = 1, n do t[i] = v end
    return t
end

local INF       = 32000
local MATE      = 30000
local MATE_BOUND= MATE - 200
local MAXPLY    = 96
local MAXSP     = 1200
local CONTEMPT  = 12
E.PROMO_ALL = false   -- true hanya untuk tes perft

-- ── tabel dasar ───────────────────────────────────────
local COLOR, TYPE = {}, {}
for p = 0, 15 do COLOR[p] = 0; TYPE[p] = 0 end
for t = 1, 6 do COLOR[t] = 1; TYPE[t] = t; COLOR[t + 8] = 2; TYPE[t + 8] = t end

local FILE, RANK = {}, {}          -- FILE 1..8, RANK 1..8
for sq = 1, 64 do FILE[sq] = (sq - 1) % 8 + 1; RANK[sq] = math.floor((sq - 1) / 8) + 1 end

local function onBoard(f, r) return f >= 1 and f <= 8 and r >= 1 and r <= 8 end
local function sqOf(f, r) return (r - 1) * 8 + f end

local KNIGHT_T, KING_T, RAYS = {}, {}, {}
local PAWN_ATT = { {}, {} }
do
local DIRS = { {0,1},{0,-1},{1,0},{-1,0},{1,1},{1,-1},{-1,1},{-1,-1} }
local KN = { {1,2},{2,1},{2,-1},{1,-2},{-1,-2},{-2,-1},{-2,1},{-1,2} }
for sq = 1, 64 do
    local f, r = FILE[sq], RANK[sq]
    KNIGHT_T[sq], KING_T[sq], RAYS[sq] = {}, {}, {}
    PAWN_ATT[1][sq], PAWN_ATT[2][sq] = {}, {}
    for _, d in ipairs(KN) do
        if onBoard(f + d[1], r + d[2]) then table.insert(KNIGHT_T[sq], sqOf(f + d[1], r + d[2])) end
    end
    for di, d in ipairs(DIRS) do
        if onBoard(f + d[1], r + d[2]) then table.insert(KING_T[sq], sqOf(f + d[1], r + d[2])) end
        local ray = {}
        local ff, rr = f + d[1], r + d[2]
        while onBoard(ff, rr) do
            ray[#ray + 1] = sqOf(ff, rr)
            ff, rr = ff + d[1], rr + d[2]
        end
        RAYS[sq][di] = ray
    end
    for _, df in ipairs({ -1, 1 }) do
        if onBoard(f + df, r + 1) then table.insert(PAWN_ATT[1][sq], sqOf(f + df, r + 1)) end
        if onBoard(f + df, r - 1) then table.insert(PAWN_ATT[2][sq], sqOf(f + df, r - 1)) end
    end
end
end

-- hak rokade yang hilang kalau kotak ini disentuh
local CM = create(64, 15)
CM[5] = 12; CM[1] = 13; CM[8] = 14
CM[61] = 3; CM[57] = 7; CM[64] = 11

-- ── zobrist (dua hash 32-bit) ─────────────────────────
local rng = 0x2F6B8C1D
local function rnd()
    rng = bit32.bxor(rng, bit32.lshift(rng, 13))
    rng = bit32.bxor(rng, bit32.rshift(rng, 17))
    rng = bit32.bxor(rng, bit32.lshift(rng, 5))
    return rng
end
local zP1, zP2 = {}, {}
for p = 0, 15 do
    zP1[p], zP2[p] = {}, {}
    for sq = 1, 64 do
        if p == 0 or p == 7 or p == 8 or p == 15 then zP1[p][sq] = 0; zP2[p][sq] = 0
        else zP1[p][sq] = rnd(); zP2[p][sq] = rnd() end
    end
end
local zC1, zC2, zE1, zE2 = {}, {}, {}, {}
for i = 0, 15 do zC1[i] = rnd(); zC2[i] = rnd() end
for f = 1, 8 do zE1[f] = rnd(); zE2[f] = rnd() end
local zS1, zS2 = rnd(), rnd()

-- ── nilai & PST (PeSTO) ───────────────────────────────
local MG_VALUE = { 82, 337, 365, 477, 1025, 0 }
local EG_VALUE = { 94, 281, 297, 512, 936, 0 }

local MG_PST = {
    { 0,0,0,0,0,0,0,0, 98,134,61,95,68,126,34,-11, -6,7,26,31,65,56,25,-20, -14,13,6,21,23,12,17,-23,
      -27,-2,-5,12,17,6,10,-25, -26,-4,-4,-10,3,3,33,-12, -35,-1,-20,-23,-15,24,38,-22, 0,0,0,0,0,0,0,0 },
    { -167,-89,-34,-49,61,-97,-15,-107, -73,-41,72,36,23,62,7,-17, -47,60,37,65,84,129,73,44,
      -9,17,19,53,37,69,18,22, -13,4,16,13,28,19,21,-8, -23,-9,12,10,19,17,25,-16,
      -29,-53,-12,-3,-1,18,-14,-19, -105,-21,-58,-33,-17,-28,-19,-23 },
    { -29,4,-82,-37,-25,-42,7,-8, -26,16,-18,-13,30,59,18,-47, -16,37,43,40,35,50,37,-2,
      -4,5,19,50,37,37,7,-2, -6,13,13,26,34,12,10,4, 0,15,15,15,14,27,18,10,
      4,15,16,0,7,21,33,1, -33,-3,-14,-21,-13,-12,-39,-21 },
    { 32,42,32,51,63,9,31,43, 27,32,58,62,80,67,26,44, -5,19,26,36,17,45,61,16,
      -24,-11,7,26,24,35,-8,-20, -36,-26,-12,-1,9,-7,6,-23, -45,-25,-16,-17,3,0,-5,-33,
      -44,-16,-20,-9,-1,11,-6,-71, -19,-13,1,17,16,7,-37,-26 },
    { -28,0,29,12,59,44,43,45, -24,-39,-5,1,-16,57,28,54, -13,-17,7,8,29,56,47,57,
      -27,-27,-16,-16,-1,17,-2,1, -9,-26,-9,-10,-2,-4,3,-3, -14,2,-11,-2,-5,2,14,5,
      -35,-8,11,2,8,15,-3,1, -1,-18,-9,10,-15,-25,-31,-50 },
    { -65,23,16,-15,-56,-34,2,13, 29,-1,-20,-7,-8,-4,-38,-29, -9,24,2,-16,-20,6,22,-22,
      -17,-20,-12,-27,-30,-25,-14,-36, -49,-1,-27,-39,-46,-44,-33,-51, -14,-14,-22,-46,-44,-30,-15,-27,
      1,7,-8,-64,-43,-16,9,8, -15,36,12,-54,8,-28,24,14 },
}
local EG_PST = {
    { 0,0,0,0,0,0,0,0, 178,173,158,134,147,132,165,187, 94,100,85,67,56,53,82,84, 32,24,13,5,-2,4,17,17,
      13,9,-3,-7,-7,-8,3,-1, 4,7,-6,1,0,-5,-1,-8, 13,8,8,10,13,0,2,-7, 0,0,0,0,0,0,0,0 },
    { -58,-38,-13,-28,-31,-27,-63,-99, -25,-8,-25,-2,-9,-25,-24,-52, -24,-20,10,9,-1,-9,-19,-41,
      -17,3,22,22,22,11,8,-18, -18,-6,16,25,16,17,4,-18, -23,-3,-1,15,10,-3,-20,-22,
      -42,-20,-10,-5,-2,-20,-23,-44, -29,-51,-23,-15,-22,-18,-50,-64 },
    { -14,-21,-11,-8,-7,-9,-17,-24, -8,-4,7,-12,-3,-13,-4,-14, 2,-8,0,-1,-2,6,0,4,
      -3,9,12,9,14,10,3,2, -6,3,13,19,7,10,-3,-9, -12,-3,8,10,13,3,-7,-15,
      -14,-18,-7,-1,4,-9,-15,-27, -23,-9,-23,-5,-9,-16,-5,-17 },
    { 13,10,18,15,12,12,8,5, 11,13,13,11,-3,3,8,3, 7,7,7,5,4,-3,-5,-3, 4,3,13,1,2,1,-1,2,
      3,5,8,4,-5,-6,-8,-11, -4,0,-5,-1,-7,-12,-8,-16, -6,-6,0,2,-9,-9,-11,-3, -9,2,3,-1,-5,-13,4,-20 },
    { -9,22,22,27,27,19,10,20, -17,20,32,41,58,25,30,0, -20,6,9,49,47,35,19,9,
      3,22,24,45,57,40,57,36, -18,28,19,47,31,34,39,23, -16,-27,15,6,9,17,10,5,
      -22,-23,-30,-16,-16,-23,-36,-32, -33,-28,-22,-43,-5,-32,-20,-41 },
    { -74,-35,-18,-18,-11,15,4,-17, -12,17,14,17,17,38,23,11, 10,17,23,15,20,45,44,13,
      -8,22,24,27,26,33,26,3, -18,-4,21,24,27,23,9,-11, -19,-3,11,21,23,16,7,-9,
      -27,-11,4,13,14,4,-5,-17, -53,-34,-21,-11,-28,-14,-24,-43 },
}

-- PSMG[p][sq] bertanda: putih +, hitam -
local PSMG, PSEG = {}, {}
for p = 0, 15 do PSMG[p] = create(64, 0); PSEG[p] = create(64, 0) end
for t = 1, 6 do
    for sq = 1, 64 do
        local f, r = FILE[sq], RANK[sq]
        local iw = (8 - r) * 8 + f
        local ib = (r - 1) * 8 + f
        PSMG[t][sq]     =  (MG_VALUE[t] + MG_PST[t][iw])
        PSEG[t][sq]     =  (EG_VALUE[t] + EG_PST[t][iw])
        PSMG[t + 8][sq] = -(MG_VALUE[t] + MG_PST[t][ib])
        PSEG[t + 8][sq] = -(EG_VALUE[t] + EG_PST[t][ib])
    end
end
local PHW = create(16, 0)
PHW[2] = 1; PHW[3] = 1; PHW[4] = 2; PHW[5] = 4
PHW[10] = 1; PHW[11] = 1; PHW[12] = 2; PHW[13] = 4

-- nilai untuk move ordering & pemangkasan
local VO = create(16, 0)
VO[1]=1; VO[2]=3; VO[3]=3; VO[4]=5; VO[5]=9; VO[6]=20
VO[9]=1; VO[10]=3; VO[11]=3; VO[12]=5; VO[13]=9; VO[14]=20
local VQ = create(16, 0)   -- nilai kasar (cp) untuk delta pruning
VQ[1]=100; VQ[2]=320; VQ[3]=330; VQ[4]=500; VQ[5]=950; VQ[6]=0
VQ[9]=100; VQ[10]=320; VQ[11]=330; VQ[12]=500; VQ[13]=950; VQ[14]=0

-- ── state posisi ──────────────────────────────────────
local board = create(64, 0)
local side, castle, ep, half = 1, 0, 0, 0
local h1, h2 = 0, 0
local mgS, egS, phase = 0, 0, 0
local kingSq = { 0, 0 }
local cnt = create(16, 0)
local sp = 0
local uCap, uCastle, uEp, uHalf = create(MAXSP, 0), create(MAXSP, 0), create(MAXSP, 0), create(MAXSP, 0)
local uH1, uH2 = create(MAXSP, 0), create(MAXSP, 0)
local uMg, uEg, uPh = create(MAXSP, 0), create(MAXSP, 0), create(MAXSP, 0)
local histH1, histH2 = create(MAXSP, 0), create(MAXSP, 0)

local function computeDerived()
    h1, h2, mgS, egS, phase = 0, 0, 0, 0, 0
    for p = 0, 15 do cnt[p] = 0 end
    for sq = 1, 64 do
        local p = board[sq]
        if p ~= 0 then
            h1 = bit32.bxor(h1, zP1[p][sq]); h2 = bit32.bxor(h2, zP2[p][sq])
            mgS = mgS + PSMG[p][sq]; egS = egS + PSEG[p][sq]
            phase = phase + PHW[p]
            cnt[p] = cnt[p] + 1
            if p == 6 then kingSq[1] = sq elseif p == 14 then kingSq[2] = sq end
        end
    end
    if side == 2 then h1 = bit32.bxor(h1, zS1); h2 = bit32.bxor(h2, zS2) end
    h1 = bit32.bxor(h1, zC1[castle]); h2 = bit32.bxor(h2, zC2[castle])
    if ep ~= 0 then h1 = bit32.bxor(h1, zE1[FILE[ep]]); h2 = bit32.bxor(h2, zE2[FILE[ep]]) end
end

-- rapikan hak rokade & en-passant (pos.arr, pos.turn, pos.castle, pos.ep)
local function normalize(pos)
    local a = pos.arr
    local c = pos.castle
    if not (a[5] == 6 and a[8] == 4)   then c = bit32.band(c, 14) end
    if not (a[5] == 6 and a[1] == 4)   then c = bit32.band(c, 13) end
    if not (a[61] == 14 and a[64] == 12) then c = bit32.band(c, 11) end
    if not (a[61] == 14 and a[57] == 12) then c = bit32.band(c, 7) end
    pos.castle = c
    local e = pos.ep or 0
    if e ~= 0 then
        local ok = false
        if pos.turn == 2 then            -- putih baru double-push, target di rank 3
            if e >= 25 and e <= 32 then e = e - 8 end
            if e >= 17 and e <= 24 and a[e] == 0 and a[e + 8] == 1 then
                local ps = e + 8
                if (FILE[ps] > 1 and a[ps - 1] == 9) or (FILE[ps] < 8 and a[ps + 1] == 9) then ok = true end
            end
        else                             -- hitam baru double-push, target di rank 6
            if e >= 33 and e <= 40 then e = e + 8 end
            if e >= 41 and e <= 48 and a[e] == 0 and a[e - 8] == 9 then
                local ps = e - 8
                if (FILE[ps] > 1 and a[ps - 1] == 1) or (FILE[ps] < 8 and a[ps + 1] == 1) then ok = true end
            end
        end
        if not ok then e = 0 end
    end
    pos.ep = e
end

local function load(pos)
    normalize(pos)
    for sq = 1, 64 do board[sq] = pos.arr[sq] end
    side, castle, ep, half = pos.turn, pos.castle, pos.ep, pos.half or 0
    computeDerived()
end

-- hash posisi tanpa mengubah state engine
function E.prepare(pos)
    local s1, s2, s3, s4, s5, s6, s7 = h1, h2, mgS, egS, phase, side, castle
    local s8, s11 = ep, half
    local s9, s10 = kingSq[1], kingSq[2]
    local saved = {}
    for sq = 1, 64 do saved[sq] = board[sq] end
    local sc = {}
    for p = 0, 15 do sc[p] = cnt[p] end
    load(pos)
    local k1, k2 = h1, h2
    for sq = 1, 64 do board[sq] = saved[sq] end
    for p = 0, 15 do cnt[p] = sc[p] end
    h1, h2, mgS, egS, phase, side, castle, ep, half = s1, s2, s3, s4, s5, s6, s7, s8, s11
    kingSq[1], kingSq[2] = s9, s10
    return k1, k2
end

function E.setPosition(pos, hl1, hl2, n)
    load(pos)
    n = math.min(n or 0, 700)
    for i = 1, n do histH1[i] = hl1[i]; histH2[i] = hl2[i] end
    sp = n + 1
    histH1[sp] = h1; histH2[sp] = h2
end

function E.getKey() return h1, h2 end
function E.verify()
    local a1, a2, a3, a4, a5 = h1, h2, mgS, egS, phase
    local k1, k2 = kingSq[1], kingSq[2]
    computeDerived()
    return a1 == h1 and a2 == h2 and a3 == mgS and a4 == egS and a5 == phase and k1 == kingSq[1] and k2 == kingSq[2]
end

-- ── serangan ──────────────────────────────────────────
local function attacked(sq, by)
    local pa = PAWN_ATT[3 - by][sq]
    local pawn = (by == 1) and 1 or 9
    for i = 1, #pa do if board[pa[i]] == pawn then return true end end
    local kn = (by == 1) and 2 or 10
    local t = KNIGHT_T[sq]
    for i = 1, #t do if board[t[i]] == kn then return true end end
    local kg = (by == 1) and 6 or 14
    t = KING_T[sq]
    for i = 1, #t do if board[t[i]] == kg then return true end end
    local rk, bs, qn
    if by == 1 then rk, bs, qn = 4, 3, 5 else rk, bs, qn = 12, 11, 13 end
    local rays = RAYS[sq]
    for d = 1, 4 do
        local ray = rays[d]
        for i = 1, #ray do
            local p = board[ray[i]]
            if p ~= 0 then
                if p == rk or p == qn then return true end
                break
            end
        end
    end
    for d = 5, 8 do
        local ray = rays[d]
        for i = 1, #ray do
            local p = board[ray[i]]
            if p ~= 0 then
                if p == bs or p == qn then return true end
                break
            end
        end
    end
    return false
end

-- ── SEE (static exchange evaluation) ─────────────────
local SEEV = create(16, 0)
SEEV[1]=100; SEEV[2]=320; SEEV[3]=330; SEEV[4]=500; SEEV[5]=950; SEEV[6]=20000
SEEV[9]=100; SEEV[10]=320; SEEV[11]=330; SEEV[12]=500; SEEV[13]=950; SEEV[14]=20000
local seeG, seeSq, seePc = create(40, 0), create(40, 0), create(40, 0)

-- penyerang termurah warna c ke kotak `to` (kotak asalnya, atau 0)
local function lva(to, c)
    local pawn = (c == 1) and 1 or 9
    local pa = PAWN_ATT[3 - c][to]
    for i = 1, #pa do if board[pa[i]] == pawn then return pa[i] end end
    local t = KNIGHT_T[to]
    for i = 1, #t do if board[t[i]] == pawn + 1 then return t[i] end end
    local rays = RAYS[to]
    for d = 5, 8 do
        local ray = rays[d]
        for i = 1, #ray do
            local p = board[ray[i]]
            if p ~= 0 then if p == pawn + 2 then return ray[i] end break end
        end
    end
    for d = 1, 4 do
        local ray = rays[d]
        for i = 1, #ray do
            local p = board[ray[i]]
            if p ~= 0 then if p == pawn + 3 then return ray[i] end break end
        end
    end
    for d = 1, 8 do
        local ray = rays[d]
        for i = 1, #ray do
            local p = board[ray[i]]
            if p ~= 0 then if p == pawn + 4 then return ray[i] end break end
        end
    end
    t = KING_T[to]
    for i = 1, #t do if board[t[i]] == pawn + 5 then return t[i] end end
    return 0
end

-- nilai bersih (cp) bagi sisi yang menangkap dari `from` ke `to`
local function see(from, to)
    local mover = board[from]
    local victim = board[to]
    seeG[1] = (victim ~= 0) and SEEV[victim] or 100
    local aVal = SEEV[mover]
    board[from] = 0
    seeSq[1] = from; seePc[1] = mover
    local nrem = 1
    local color = 3 - COLOR[mover]
    local d = 0
    while true do
        d = d + 1
        seeG[d + 1] = aVal - seeG[d]
        if math.max(-seeG[d], seeG[d + 1]) < 0 then break end
        local sq = lva(to, color)
        if sq == 0 or d >= 30 then break end
        local p = board[sq]
        aVal = SEEV[p]
        nrem = nrem + 1; seeSq[nrem] = sq; seePc[nrem] = p
        board[sq] = 0
        color = 3 - color
    end
    for i = 1, nrem do board[seeSq[i]] = seePc[i] end
    local k = d - 1
    while k >= 1 do
        seeG[k] = -math.max(-seeG[k], seeG[k + 1])
        k = k - 1
    end
    return seeG[1]
end
E.see = function(f, t) return see(f, t) end

-- ── make / unmake ─────────────────────────────────────
local function makeMove(from, to, promo)
    sp = sp + 1
    local p = board[from]
    local cap = board[to]
    uCap[sp] = cap; uCastle[sp] = castle; uEp[sp] = ep; uHalf[sp] = half
    uH1[sp] = h1; uH2[sp] = h2; uMg[sp] = mgS; uEg[sp] = egS; uPh[sp] = phase
    local us = side
    local t = TYPE[p]

    h1 = bit32.bxor(h1, zC1[castle]); h2 = bit32.bxor(h2, zC2[castle])
    if ep ~= 0 then
        local fe = FILE[ep]
        h1 = bit32.bxor(h1, zE1[fe]); h2 = bit32.bxor(h2, zE2[fe])
    end

    board[from] = 0
    local np = p
    if promo ~= 0 then np = promo + ((us == 1) and 0 or 8) end
    h1 = bit32.bxor(h1, zP1[p][from]); h2 = bit32.bxor(h2, zP2[p][from])
    if cap ~= 0 then
        h1 = bit32.bxor(h1, zP1[cap][to]); h2 = bit32.bxor(h2, zP2[cap][to])
        mgS = mgS - PSMG[cap][to]; egS = egS - PSEG[cap][to]
        phase = phase - PHW[cap]
        cnt[cap] = cnt[cap] - 1
    end
    board[to] = np
    h1 = bit32.bxor(h1, zP1[np][to]); h2 = bit32.bxor(h2, zP2[np][to])
    mgS = mgS - PSMG[p][from] + PSMG[np][to]
    egS = egS - PSEG[p][from] + PSEG[np][to]
    if np ~= p then
        phase = phase + PHW[np]
        cnt[p] = cnt[p] - 1; cnt[np] = cnt[np] + 1
    end

    local newEp = 0
    if t == 1 then
        half = 0
        local d = to - from
        if d == 16 or d == -16 then
            local enemyPawn = (us == 1) and 9 or 1
            local ff = FILE[to]
            if (ff > 1 and board[to - 1] == enemyPawn) or (ff < 8 and board[to + 1] == enemyPawn) then
                newEp = (d == 16) and (from + 8) or (from - 8)
            end
        elseif cap == 0 and to == ep and FILE[to] ~= FILE[from] then
            local csq = (us == 1) and (to - 8) or (to + 8)
            local cp = board[csq]
            board[csq] = 0
            h1 = bit32.bxor(h1, zP1[cp][csq]); h2 = bit32.bxor(h2, zP2[cp][csq])
            mgS = mgS - PSMG[cp][csq]; egS = egS - PSEG[cp][csq]
            cnt[cp] = cnt[cp] - 1
        end
    else
        if cap ~= 0 then half = 0 else half = half + 1 end
        if t == 6 then
            kingSq[us] = to
            local rf, rt
            if to - from == 2 then rf, rt = to + 1, to - 1
            elseif from - to == 2 then rf, rt = to - 2, to + 1 end
            if rf then
                local rp = board[rf]
                board[rf] = 0; board[rt] = rp
                h1 = bit32.bxor(h1, bit32.bxor(zP1[rp][rf], zP1[rp][rt])); h2 = bit32.bxor(h2, bit32.bxor(zP2[rp][rf], zP2[rp][rt]))
                mgS = mgS - PSMG[rp][rf] + PSMG[rp][rt]
                egS = egS - PSEG[rp][rf] + PSEG[rp][rt]
            end
        end
    end

    castle = bit32.band(castle, CM[from], CM[to])
    h1 = bit32.bxor(h1, zC1[castle]); h2 = bit32.bxor(h2, zC2[castle])
    ep = newEp
    if newEp ~= 0 then
        local fe = FILE[newEp]
        h1 = bit32.bxor(h1, zE1[fe]); h2 = bit32.bxor(h2, zE2[fe])
    end
    side = 3 - us
    h1 = bit32.bxor(h1, zS1); h2 = bit32.bxor(h2, zS2)
    histH1[sp] = h1; histH2[sp] = h2
end

local function unmakeMove(from, to, promo)
    local us = 3 - side
    local cap = uCap[sp]
    local np = board[to]
    local p = np
    if promo ~= 0 then
        p = (us == 1) and 1 or 9
        cnt[np] = cnt[np] - 1; cnt[p] = cnt[p] + 1
    end
    local t = TYPE[p]
    board[from] = p
    if t == 1 and cap == 0 and uEp[sp] ~= 0 and to == uEp[sp] and FILE[to] ~= FILE[from] then
        board[to] = 0
        if us == 1 then board[to - 8] = 9; cnt[9] = cnt[9] + 1
        else board[to + 8] = 1; cnt[1] = cnt[1] + 1 end
    else
        board[to] = cap
        if cap ~= 0 then cnt[cap] = cnt[cap] + 1 end
        if t == 6 then
            kingSq[us] = from
            if to - from == 2 then board[to + 1] = board[to - 1]; board[to - 1] = 0
            elseif from - to == 2 then board[to - 2] = board[to + 1]; board[to + 1] = 0 end
        end
    end
    castle = uCastle[sp]; ep = uEp[sp]; half = uHalf[sp]
    h1 = uH1[sp]; h2 = uH2[sp]; mgS = uMg[sp]; egS = uEg[sp]; phase = uPh[sp]
    sp = sp - 1
    side = us
end

local function makeNull()
    sp = sp + 1
    uEp[sp] = ep; uHalf[sp] = half; uH1[sp] = h1; uH2[sp] = h2
    if ep ~= 0 then
        local fe = FILE[ep]
        h1 = bit32.bxor(h1, zE1[fe]); h2 = bit32.bxor(h2, zE2[fe])
        ep = 0
    end
    half = half + 1
    side = 3 - side
    h1 = bit32.bxor(h1, zS1); h2 = bit32.bxor(h2, zS2)
    histH1[sp] = h1; histH2[sp] = h2
end
local function unmakeNull()
    ep = uEp[sp]; half = uHalf[sp]; h1 = uH1[sp]; h2 = uH2[sp]
    side = 3 - side
    sp = sp - 1
end

-- ── generator langkah (pseudo-legal) ──────────────────
local LF, LT, LP, LS = {}, {}, {}, {}
for i = 0, 130 do
    LF[i], LT[i], LP[i], LS[i] = create(256, 0), create(256, 0), create(256, 0), create(256, 0)
end

local function addPromo(lf, lt, lp, n, from, to)
    n = n + 1; lf[n] = from; lt[n] = to; lp[n] = 5
    if E.PROMO_ALL then
        n = n + 1; lf[n] = from; lt[n] = to; lp[n] = 4
        n = n + 1; lf[n] = from; lt[n] = to; lp[n] = 3
        n = n + 1; lf[n] = from; lt[n] = to; lp[n] = 2
    end
    return n
end

local function genMoves(ply, capsOnly)
    local lf, lt, lp = LF[ply], LT[ply], LP[ply]
    local n = 0
    local us = side
    local them = 3 - us

    for sq = 1, 64 do
        local p = board[sq]
        if p ~= 0 and COLOR[p] == us then
            local t = TYPE[p]
            if t == 1 then
                if us == 1 then
                    local f1 = sq + 8
                    if board[f1] == 0 then
                        if f1 >= 57 then n = addPromo(lf, lt, lp, n, sq, f1)
                        elseif not capsOnly then
                            n = n + 1; lf[n] = sq; lt[n] = f1; lp[n] = 0
                            if sq <= 16 and board[sq + 16] == 0 then
                                n = n + 1; lf[n] = sq; lt[n] = sq + 16; lp[n] = 0
                            end
                        end
                    end
                else
                    local f1 = sq - 8
                    if board[f1] == 0 then
                        if f1 <= 8 then n = addPromo(lf, lt, lp, n, sq, f1)
                        elseif not capsOnly then
                            n = n + 1; lf[n] = sq; lt[n] = f1; lp[n] = 0
                            if sq >= 49 and board[sq - 16] == 0 then
                                n = n + 1; lf[n] = sq; lt[n] = sq - 16; lp[n] = 0
                            end
                        end
                    end
                end
                local pa = PAWN_ATT[us][sq]
                for i = 1, #pa do
                    local to = pa[i]
                    local tp = board[to]
                    if tp ~= 0 then
                        if COLOR[tp] == them then
                            if to >= 57 or to <= 8 then n = addPromo(lf, lt, lp, n, sq, to)
                            else n = n + 1; lf[n] = sq; lt[n] = to; lp[n] = 0 end
                        end
                    elseif to == ep then
                        n = n + 1; lf[n] = sq; lt[n] = to; lp[n] = 0
                    end
                end
            elseif t == 2 then
                local tt = KNIGHT_T[sq]
                for i = 1, #tt do
                    local to = tt[i]
                    local tp = board[to]
                    if tp == 0 then
                        if not capsOnly then n = n + 1; lf[n] = sq; lt[n] = to; lp[n] = 0 end
                    elseif COLOR[tp] == them then
                        n = n + 1; lf[n] = sq; lt[n] = to; lp[n] = 0
                    end
                end
            elseif t == 6 then
                local tt = KING_T[sq]
                for i = 1, #tt do
                    local to = tt[i]
                    local tp = board[to]
                    if tp == 0 then
                        if not capsOnly then n = n + 1; lf[n] = sq; lt[n] = to; lp[n] = 0 end
                    elseif COLOR[tp] == them then
                        n = n + 1; lf[n] = sq; lt[n] = to; lp[n] = 0
                    end
                end
                if not capsOnly then
                    if us == 1 and sq == 5 then
                        if bit32.band(castle, 1) ~= 0 and board[6] == 0 and board[7] == 0
                            and not attacked(5, 2) and not attacked(6, 2) then
                            n = n + 1; lf[n] = 5; lt[n] = 7; lp[n] = 0
                        end
                        if bit32.band(castle, 2) ~= 0 and board[4] == 0 and board[3] == 0 and board[2] == 0
                            and not attacked(5, 2) and not attacked(4, 2) then
                            n = n + 1; lf[n] = 5; lt[n] = 3; lp[n] = 0
                        end
                    elseif us == 2 and sq == 61 then
                        if bit32.band(castle, 4) ~= 0 and board[62] == 0 and board[63] == 0
                            and not attacked(61, 1) and not attacked(62, 1) then
                            n = n + 1; lf[n] = 61; lt[n] = 63; lp[n] = 0
                        end
                        if bit32.band(castle, 8) ~= 0 and board[60] == 0 and board[59] == 0 and board[58] == 0
                            and not attacked(61, 1) and not attacked(60, 1) then
                            n = n + 1; lf[n] = 61; lt[n] = 59; lp[n] = 0
                        end
                    end
                end
            else
                local d0, d1 = 1, 8
                if t == 3 then d0 = 5 elseif t == 4 then d1 = 4 end
                local rays = RAYS[sq]
                for d = d0, d1 do
                    local ray = rays[d]
                    for i = 1, #ray do
                        local to = ray[i]
                        local tp = board[to]
                        if tp == 0 then
                            if not capsOnly then n = n + 1; lf[n] = sq; lt[n] = to; lp[n] = 0 end
                        else
                            if COLOR[tp] == them then n = n + 1; lf[n] = sq; lt[n] = to; lp[n] = 0 end
                            break
                        end
                    end
                end
            end
        end
    end
    return n
end

-- ── evaluasi ──────────────────────────────────────────
local wCnt, bCnt = create(10, 0), create(10, 0)
local wMin, bMax = create(10, 9), create(10, 0)
local wpf, wpr, bpf, bpr = {}, {}, {}, {}
local zoneW, zoneB = create(64, 0), create(64, 0)
local stamp = 0
local PASS_MG = { 0, 5, 10, 20, 35, 60, 100, 0 }
local PASS_EG = { 0, 10, 20, 40, 70, 120, 200, 0 }
local ATT_W = { 0, 2, 2, 3, 5, 0 }
local CORNER = {}
for sq = 1, 64 do
    local f, r = FILE[sq], RANK[sq]
    CORNER[sq] = 6 - (math.min(f - 1, 8 - f) + math.min(r - 1, 8 - r))
end

local function kingShield(ksq, c)
    local f, r = FILE[ksq], RANK[ksq]
    local back
    if c == 1 then back = r <= 2 else back = r >= 7 end
    if not back then return 0 end
    local pawn = (c == 1) and 1 or 9
    local step = (c == 1) and 8 or -8
    local ownCnt = (c == 1) and wCnt or bCnt
    local oppCnt = (c == 1) and bCnt or wCnt
    local score = 0
    for df = -1, 1 do
        local ff = f + df
        if ff >= 1 and ff <= 8 then
            local s1 = ksq + step + df
            local s2 = ksq + 2 * step + df
            if board[s1] == pawn then score = score + 12
            elseif board[s2] == pawn then score = score + 6
            else
                score = score - 14
                if ownCnt[ff + 1] == 0 then
                    score = score - 8
                    if oppCnt[ff + 1] == 0 then score = score - 8 end
                end
            end
        end
    end
    return score
end

local function evaluate()
    local mg, eg = mgS, egS
    stamp = stamp + 1
    for f = 1, 10 do wCnt[f] = 0; bCnt[f] = 0; wMin[f] = 9; bMax[f] = 0 end
    local nw, nb = 0, 0
    for sq = 9, 56 do
        local p = board[sq]
        if p == 1 then
            local f, r = FILE[sq] + 1, RANK[sq]
            wCnt[f] = wCnt[f] + 1
            if r < wMin[f] then wMin[f] = r end
            nw = nw + 1; wpf[nw] = f; wpr[nw] = r
        elseif p == 9 then
            local f, r = FILE[sq] + 1, RANK[sq]
            bCnt[f] = bCnt[f] + 1
            if r > bMax[f] then bMax[f] = r end
            nb = nb + 1; bpf[nb] = f; bpr[nb] = r
        end
    end
    -- pion putih
    for i = 1, nw do
        local f, r = wpf[i], wpr[i]
        if bMax[f - 1] <= r and bMax[f] <= r and bMax[f + 1] <= r then
            mg = mg + PASS_MG[r]; eg = eg + PASS_EG[r]
        end
        if wCnt[f - 1] == 0 and wCnt[f + 1] == 0 then mg = mg - 12; eg = eg - 18 end
    end
    for i = 1, nb do
        local f, r = bpf[i], bpr[i]
        if wMin[f - 1] >= r and wMin[f] >= r and wMin[f + 1] >= r then
            local rr = 9 - r
            mg = mg - PASS_MG[rr]; eg = eg - PASS_EG[rr]
        end
        if bCnt[f - 1] == 0 and bCnt[f + 1] == 0 then mg = mg + 12; eg = eg + 18 end
    end
    for f = 2, 9 do
        if wCnt[f] > 1 then mg = mg - 10 * (wCnt[f] - 1); eg = eg - 20 * (wCnt[f] - 1) end
        if bCnt[f] > 1 then mg = mg + 10 * (bCnt[f] - 1); eg = eg + 20 * (bCnt[f] - 1) end
    end

    -- zona raja
    local wk, bk = kingSq[1], kingSq[2]
    zoneW[wk] = stamp
    local kt = KING_T[wk]
    for i = 1, #kt do zoneW[kt[i]] = stamp end
    zoneB[bk] = stamp
    kt = KING_T[bk]
    for i = 1, #kt do zoneB[kt[i]] = stamp end

    local uW, aW, uB, aB = 0, 0, 0, 0     -- serangan putih ke raja hitam, dan sebaliknya
    for sq = 1, 64 do
        local p = board[sq]
        if p ~= 0 then
            local t = TYPE[p]
            if t >= 2 and t <= 5 then
                local c = COLOR[p]
                local zone = (c == 1) and zoneB or zoneW
                local mob, hits = 0, 0
                if t == 2 then
                    local tt = KNIGHT_T[sq]
                    for i = 1, #tt do
                        local to = tt[i]
                        local q = board[to]
                        if q == 0 or COLOR[q] ~= c then
                            mob = mob + 1
                            if zone[to] == stamp then hits = hits + 1 end
                        end
                    end
                else
                    local d0, d1 = 1, 8
                    if t == 3 then d0 = 5 elseif t == 4 then d1 = 4 end
                    local rays = RAYS[sq]
                    for d = d0, d1 do
                        local ray = rays[d]
                        for i = 1, #ray do
                            local to = ray[i]
                            local q = board[to]
                            if q == 0 then
                                mob = mob + 1
                                if zone[to] == stamp then hits = hits + 1 end
                            else
                                if COLOR[q] ~= c then
                                    mob = mob + 1
                                    if zone[to] == stamp then hits = hits + 1 end
                                end
                                break
                            end
                        end
                    end
                end
                local mM, mE
                if t == 2 then mM = (mob - 4) * 4; mE = (mob - 4) * 4
                elseif t == 3 then mM = (mob - 6) * 3; mE = (mob - 6) * 4
                elseif t == 4 then mM = (mob - 7) * 2; mE = (mob - 7) * 4
                else mM = (mob - 13); mE = (mob - 13) * 2 end
                local bm, be = 0, 0
                if t == 4 then
                    local f = FILE[sq] + 1
                    local own = (c == 1) and wCnt[f] or bCnt[f]
                    local opp = (c == 1) and bCnt[f] or wCnt[f]
                    if own == 0 then
                        if opp == 0 then bm = 25; be = 15 else bm = 12; be = 10 end
                    end
                    local r = RANK[sq]
                    if (c == 1 and r == 7) or (c == 2 and r == 2) then bm = bm + 10; be = be + 20 end
                elseif t == 2 then
                    local ff, r = FILE[sq], RANK[sq]
                    local f = ff + 1
                    if c == 1 then
                        if r >= 4 and r <= 6 and bMax[f - 1] <= r and bMax[f + 1] <= r
                            and ((ff > 1 and board[sq - 9] == 1) or (ff < 8 and board[sq - 7] == 1)) then
                            bm = 18; be = 8
                        end
                    else
                        if r >= 3 and r <= 5 and wMin[f - 1] >= r and wMin[f + 1] >= r
                            and ((ff > 1 and board[sq + 7] == 9) or (ff < 8 and board[sq + 9] == 9)) then
                            bm = 18; be = 8
                        end
                    end
                end
                if hits > 0 then
                    if c == 1 then uW = uW + ATT_W[t] + hits; aW = aW + 1
                    else uB = uB + ATT_W[t] + hits; aB = aB + 1 end
                end
                if c == 1 then mg = mg + mM + bm; eg = eg + mE + be
                else mg = mg - mM - bm; eg = eg - mE - be end
            end
        end
    end

    -- pasangan gajah
    if cnt[3] >= 2 then mg = mg + 30; eg = eg + 45 end
    if cnt[11] >= 2 then mg = mg - 30; eg = eg - 45 end

    -- keamanan raja (mg saja)
    local dW, dB = 0, 0   -- bahaya untuk raja putih (dB: oleh hitam) / raja hitam
    if aB >= 2 then dW = math.min(500, uB * uB / 3) elseif aB == 1 then dW = uB end
    if aW >= 2 then dB = math.min(500, uW * uW / 3) elseif aW == 1 then dB = uW end
    mg = mg - dW + dB
    mg = mg + kingShield(wk, 1) - kingShield(bk, 2)

    -- mop-up: raja lawan tinggal sendiri
    if egS > 300 and cnt[10] + cnt[11] + cnt[12] + cnt[13] == 0 then
        local dist = math.abs(FILE[wk] - FILE[bk]) + math.abs(RANK[wk] - RANK[bk])
        eg = eg + 10 * CORNER[bk] + 5 * (14 - dist)
    elseif egS < -300 and cnt[2] + cnt[3] + cnt[4] + cnt[5] == 0 then
        local dist = math.abs(FILE[wk] - FILE[bk]) + math.abs(RANK[wk] - RANK[bk])
        eg = eg - 10 * CORNER[wk] - 5 * (14 - dist)
    end

    local ph = phase
    if ph > 24 then ph = 24 end
    local raw = mg * ph + eg * (24 - ph)
    if side == 2 then raw = -raw end
    return math.floor(raw / 24) + 10
end
E.evaluate = function() return evaluate() end

-- ── TT, killer, history ───────────────────────────────
local TT_SIZE = 262144
local ttK, ttD, ttF, ttS, ttM = create(TT_SIZE, 0), create(TT_SIZE, -1), create(TT_SIZE, 0), create(TT_SIZE, 0), create(TT_SIZE, 0)
local TT_EXACT, TT_LOWER, TT_UPPER = 1, 2, 3
local K1, K2 = create(130, 0), create(130, 0)
local PF, PT = create(130, 0), create(130, 0)   -- langkah sebelumnya per ply
local CMV = create(4160, 0)                      -- countermove
local HIST = { create(4160, 0), create(4160, 0) }
local QF, QT = {}, {}
for i = 0, 130 do QF[i] = create(256, 0); QT[i] = create(256, 0) end

local LMR = {}
for d = 1, 64 do
    LMR[d] = {}
    for m = 1, 64 do LMR[d][m] = math.floor(0.6 + math.log(d) * math.log(m) / 2.2) end
end

-- ── kontrol waktu ─────────────────────────────────────
local nodes, stopped = 0, false
local haveMove = false
local sliceStart, cpuUsed, wallStart = 0, 0, 0
local sliceLen, hardCpu, softCpu, hardWall, softWall = 0.006, 2, 1, 10, 5
local abortFn, yieldFn = nil, nil

local function checkTime()
    local now = os.clock()
    if now - sliceStart >= sliceLen then
        cpuUsed = cpuUsed + (now - sliceStart)
        if abortFn and abortFn() then stopped = true; return end
        if yieldFn then yieldFn() end
        sliceStart = os.clock()
        now = sliceStart
    end
    if abortFn and abortFn() then stopped = true; return end
    if haveMove then
        if cpuUsed + (now - sliceStart) >= hardCpu then stopped = true
        elseif now - wallStart >= hardWall then stopped = true end
    end
end

-- ── helper search ─────────────────────────────────────
local function isRepetition()
    local lim = sp - half
    if lim < 1 then lim = 1 end
    local i = sp - 2
    while i >= lim do
        if histH1[i] == h1 and histH2[i] == h2 then return true end
        i = i - 2
    end
    return false
end

local function insufficient()
    if cnt[1] + cnt[9] + cnt[4] + cnt[12] + cnt[5] + cnt[13] > 0 then return false end
    return cnt[2] + cnt[3] + cnt[10] + cnt[11] <= 1
end

local function drawScore(ply)
    if ply % 2 == 0 then return -CONTEMPT end
    return CONTEMPT
end

local function scoreMoves(ply, n, ttf, ttt, ttp, useKill, cm)
    local lf, lt, lp, ls = LF[ply], LT[ply], LP[ply], LS[ply]
    local k1, k2 = 0, 0
    if useKill then k1 = K1[ply]; k2 = K2[ply] end
    local hist = HIST[side]
    for i = 1, n do
        local f, t, pr = lf[i], lt[i], lp[i]
        local victim = board[t]
        local mover = board[f]
        local s
        if f == ttf and t == ttt and pr == ttp then
            s = 3000000
        elseif victim ~= 0 then
            local v, a = VO[victim], VO[mover]
            if v >= a then s = 2000000 + 16 * v - a
            else
                local sv = see(f, t)
                if sv >= 0 then s = 2000000 + 16 * v - a else s = 1000000 + sv end
            end
            if pr ~= 0 then s = s + 500000 end
        elseif pr ~= 0 then
            s = 1900000 + pr
        elseif TYPE[mover] == 1 and t == ep and FILE[t] ~= FILE[f] then
            s = 2000000 + 15
        else
            local key = f * 128 + t
            if key == k1 then s = 1800000
            elseif key == k2 then s = 1700000
            elseif key == cm then s = 1600000
            else s = hist[(f - 1) * 64 + t] end
        end
        ls[i] = s
    end
end

local function pickMove(ply, i, n)
    local lf, lt, lp, ls = LF[ply], LT[ply], LP[ply], LS[ply]
    local bi, bs = i, ls[i]
    for j = i + 1, n do
        if ls[j] > bs then bi = j; bs = ls[j] end
    end
    if bi ~= i then
        lf[i], lf[bi] = lf[bi], lf[i]
        lt[i], lt[bi] = lt[bi], lt[i]
        lp[i], lp[bi] = lp[bi], lp[i]
        ls[i], ls[bi] = ls[bi], ls[i]
    end
end

-- ── quiescence ────────────────────────────────────────
local function qsearch(alpha, beta, ply, qply)
    nodes = nodes + 1
    if bit32.band(nodes, 255) == 0 then checkTime() end
    if stopped then return 0 end
    if ply >= 120 then return evaluate() end

    local us = side
    local inChk = false
    if qply <= 1 then inChk = attacked(kingSq[us], 3 - us) end
    local best, stand
    if inChk then
        best = -INF
    else
        stand = evaluate()
        if stand >= beta then return stand end
        if stand > alpha then alpha = stand end
        best = stand
    end

    local n = genMoves(ply, not inChk)
    scoreMoves(ply, n, 0, 0, 0, false, 0)
    local lf, lt, lp, ls = LF[ply], LT[ply], LP[ply], LS[ply]
    local legal = 0
    for i = 1, n do
        pickMove(ply, i, n)
        local f, t, pr = lf[i], lt[i], lp[i]
        local skip = false
        if not inChk then
            local victim = board[t]
            if pr == 0 then
                local vq = (victim ~= 0) and VQ[victim] or 100
                if stand + vq + 200 < alpha then skip = true
                elseif victim ~= 0 and ls[i] < 1500000 then skip = true end
            end
        end
        if not skip then
            makeMove(f, t, pr)
            if not attacked(kingSq[us], 3 - us) then
                legal = legal + 1
                local score = -qsearch(-beta, -alpha, ply + 1, qply + 1)
                unmakeMove(f, t, pr)
                if stopped then return 0 end
                if score > best then
                    best = score
                    if score > alpha then
                        alpha = score
                        if alpha >= beta then return best end
                    end
                end
            else
                unmakeMove(f, t, pr)
            end
        end
    end
    if inChk and legal == 0 then return -MATE + ply end
    return best
end

-- ── search utama (negamax + PVS) ──────────────────────
local function search(depth, alpha, beta, ply, allowNull)
    nodes = nodes + 1
    if bit32.band(nodes, 255) == 0 then checkTime() end
    if stopped then return 0 end
    if ply >= MAXPLY then return evaluate() end

    if half >= 100 or isRepetition() or insufficient() then return drawScore(ply) end

    -- mate distance pruning
    if alpha < -MATE + ply then alpha = -MATE + ply end
    if beta > MATE - ply - 1 then beta = MATE - ply - 1 end
    if alpha >= beta then return alpha end

    local us = side
    local them = 3 - us
    local inCheck = attacked(kingSq[us], them)
    if inCheck then depth = depth + 1 end
    if depth <= 0 then return qsearch(alpha, beta, ply, 0) end

    local pv = (beta - alpha) > 1

    -- transposition table
    local idx = (h1 % TT_SIZE) + 1
    local ttf, ttt, ttp = 0, 0, 0
    if ttK[idx] == h2 then
        local m = ttM[idx]
        if m ~= 0 then
            ttf = m % 128
            ttt = math.floor(m / 128) % 128
            ttp = math.floor(m / 16384)
        end
        if ttD[idx] >= depth and not pv then
            local s = ttS[idx]
            if s > MATE_BOUND then s = s - ply elseif s < -MATE_BOUND then s = s + ply end
            local fl = ttF[idx]
            if fl == TT_EXACT then return s
            elseif fl == TT_LOWER and s >= beta then return s
            elseif fl == TT_UPPER and s <= alpha then return s end
        end
    end

    local staticEval = -INF
    if not inCheck then
        staticEval = evaluate()
        if not pv and depth <= 6 and math.abs(beta) < MATE_BOUND and staticEval - 85 * depth >= beta then
            return staticEval - 85 * depth
        end
        -- null move (hanya kalau punya bidak selain pion/raja)
        if allowNull and not pv and depth >= 3 and staticEval >= beta and math.abs(beta) < MATE_BOUND then
            local hasPieces
            if us == 1 then hasPieces = (cnt[2] + cnt[3] + cnt[4] + cnt[5]) > 0
            else hasPieces = (cnt[10] + cnt[11] + cnt[12] + cnt[13]) > 0 end
            if hasPieces then
                local R = 3 + math.floor(depth / 6)
                makeNull()
                PF[ply] = 0; PT[ply] = 0
                local score = -search(depth - 1 - R, -beta, -beta + 1, ply + 1, false)
                unmakeNull()
                if stopped then return 0 end
                if score >= beta then
                    if score > MATE_BOUND then score = beta end
                    return score
                end
            end
        end
    end
    if ttf == 0 and depth >= 5 then depth = depth - 1 end   -- IIR

    local n = genMoves(ply, false)
    local pf, pt = PF[ply - 1], PT[ply - 1]
    local cm = 0
    if pf > 0 then cm = CMV[(pf - 1) * 64 + pt] end
    scoreMoves(ply, n, ttf, ttt, ttp, true, cm)
    local lf, lt, lp, ls = LF[ply], LT[ply], LP[ply], LS[ply]
    local qf, qt = QF[ply], QT[ply]
    local nq = 0
    local hist = HIST[us]

    local best = -INF
    local bf, bt, bp = 0, 0, 0
    local origAlpha = alpha
    local legal = 0
    local k1, k2 = K1[ply], K2[ply]

    for i = 1, n do
        pickMove(ply, i, n)
        local f, t, pr = lf[i], lt[i], lp[i]
        local victim = board[t]
        local isQuiet = (victim == 0 and pr == 0 and not (TYPE[board[f]] == 1 and t == ep and FILE[t] ~= FILE[f]))
        local key = f * 128 + t
        local isKiller = (key == k1 or key == k2 or key == cm)
        local sc = ls[i]

        local skip = false
        if not pv and not inCheck and isQuiet and legal > 0 and best > -MATE_BOUND then
            if depth <= 3 and legal >= 4 + depth * depth then skip = true end   -- late move pruning
        end
        if not pv and not inCheck and victim ~= 0 and sc < 1500000 and depth <= 3 and legal > 0 and best > -MATE_BOUND then
            skip = true                                                           -- tangkapan rugi (SEE<0)
        end
        if not skip then
            makeMove(f, t, pr)
            PF[ply] = f; PT[ply] = t
            if attacked(kingSq[us], them) then
                unmakeMove(f, t, pr)
            else
                legal = legal + 1
                local givesCheck = false
                local prune = false
                if not pv and not inCheck and isQuiet and legal > 1 and depth <= 2
                    and staticEval + 140 * depth <= alpha and best > -MATE_BOUND then
                    givesCheck = attacked(kingSq[side], us)
                    if not givesCheck then prune = true end
                end
                if prune then
                    unmakeMove(f, t, pr)
                else
                    local newDepth = depth - 1
                    local score
                    if legal == 1 then
                        score = -search(newDepth, -beta, -alpha, ply + 1, true)
                    else
                        local r = 0
                        if depth >= 3 and legal > 3 and isQuiet and not inCheck then
                            r = LMR[math.min(depth, 64)][math.min(legal, 64)]
                            if pv then r = r - 1 end
                            if isKiller then r = r - 1 end
                            if r < 0 then r = 0 end
                            if r > newDepth - 1 then r = newDepth - 1 end
                            if r < 0 then r = 0 end
                        end
                        score = -search(newDepth - r, -alpha - 1, -alpha, ply + 1, true)
                        if score > alpha and r > 0 then
                            score = -search(newDepth, -alpha - 1, -alpha, ply + 1, true)
                        end
                        if score > alpha and score < beta then
                            score = -search(newDepth, -beta, -alpha, ply + 1, true)
                        end
                    end
                    unmakeMove(f, t, pr)
                    if stopped then return 0 end
                    if score > best then
                        best = score; bf, bt, bp = f, t, pr
                        if score > alpha then
                            alpha = score
                            if alpha >= beta then
                                if isQuiet then
                                    if K1[ply] ~= key then K2[ply] = K1[ply]; K1[ply] = key end
                                    if pf > 0 then CMV[(pf - 1) * 64 + pt] = key end
                                    local bonus = depth * depth
                                    local hi = (f - 1) * 64 + t
                                    local v = hist[hi] + bonus
                                    if v > 16000 then v = 16000 end
                                    hist[hi] = v
                                    for j = 1, nq do
                                        local hj = (qf[j] - 1) * 64 + qt[j]
                                        local w = hist[hj] - bonus
                                        if w < -16000 then w = -16000 end
                                        hist[hj] = w
                                    end
                                end
                                break
                            end
                        end
                    end
                    if isQuiet then nq = nq + 1; qf[nq] = f; qt[nq] = t end
                end
            end
        end
    end

    if legal == 0 then
        if inCheck then return -MATE + ply end
        return drawScore(ply)
    end

    local flag
    if best <= origAlpha then flag = TT_UPPER
    elseif best >= beta then flag = TT_LOWER
    else flag = TT_EXACT end
    if ttK[idx] ~= h2 or depth >= ttD[idx] or flag == TT_EXACT then
        local s = best
        if s > MATE_BOUND then s = s + ply elseif s < -MATE_BOUND then s = s - ply end
        if bf == 0 and ttK[idx] == h2 then
            ttM[idx] = ttM[idx]
        else
            ttM[idx] = (bf ~= 0) and (bf + bt * 128 + bp * 16384) or 0
        end
        ttK[idx] = h2; ttD[idx] = depth; ttF[idx] = flag; ttS[idx] = s
    end
    return best
end

-- ── root ──────────────────────────────────────────────
local rf, rt, rp, rs = {}, {}, {}, {}
local rootN = 0
local bestF, bestT, bestP, bestScore = 0, 0, 0, 0
local rootInCheck = false

local function searchRoot(depth, alpha, beta)
    local us = side
    local best = -INF
    for i = 1, rootN do
        local f, t, pr = rf[i], rt[i], rp[i]
        local victim = board[t]
        local isQuiet = (victim == 0 and pr == 0 and not (TYPE[board[f]] == 1 and t == ep and FILE[t] ~= FILE[f]))
        makeMove(f, t, pr)
        PF[0] = f; PT[0] = t
        local newDepth = depth - 1
        local score
        if i == 1 then
            score = -search(newDepth, -beta, -alpha, 1, true)
        else
            local r = 0
            if depth >= 3 and i > 4 and isQuiet and not rootInCheck then
                r = 1
                if i > 12 then r = 2 end
                if r > newDepth - 1 then r = math.max(0, newDepth - 1) end
            end
            score = -search(newDepth - r, -alpha - 1, -alpha, 1, true)
            if score > alpha and r > 0 then score = -search(newDepth, -alpha - 1, -alpha, 1, true) end
            if score > alpha and score < beta then score = -search(newDepth, -beta, -alpha, 1, true) end
        end
        unmakeMove(f, t, pr)
        if stopped then return best end
        rs[i] = score
        if score > best then best = score end
        if score > alpha then
            alpha = score
            bestF, bestT, bestP, bestScore = f, t, pr, score
            haveMove = true
            if alpha >= beta then break end
        end
    end
    return best
end

local function moveToFront(idx)
    local f, t, pr, s = rf[idx], rt[idx], rp[idx], rs[idx]
    for i = idx, 2, -1 do rf[i] = rf[i - 1]; rt[i] = rt[i - 1]; rp[i] = rp[i - 1]; rs[i] = rs[i - 1] end
    rf[1], rt[1], rp[1], rs[1] = f, t, pr, s
end

-- daftar langkah legal di posisi saat ini
function E.legalMoves()
    local out = {}
    local us = side
    local n = genMoves(0, false)
    for i = 1, n do
        local f, t, pr = LF[0][i], LT[0][i], LP[0][i]
        makeMove(f, t, pr)
        local ok = not attacked(kingSq[us], 3 - us)
        unmakeMove(f, t, pr)
        if ok then out[#out + 1] = { f = f, t = t, p = pr } end
    end
    return out
end

function E.inCheck() return attacked(kingSq[side], 3 - side) end

function E.search(opts)
    opts = opts or {}
    hardCpu  = opts.cpu or 2
    softCpu  = hardCpu * 0.45
    hardWall = opts.wall or 10
    softWall = hardWall * 0.5
    sliceLen = opts.slice or 0.006
    abortFn, yieldFn = opts.abort, opts.yield
    local maxDepth = opts.maxDepth or 40
    local onIter = opts.onIter

    nodes, stopped, haveMove = 0, false, false
    cpuUsed, wallStart = 0, os.clock()
    sliceStart = wallStart
    for i = 0, 129 do K1[i] = 0; K2[i] = 0 end
    for c = 1, 2 do
        local h = HIST[c]
        for i = 1, 4160 do h[i] = math.floor(h[i] / 4) end   -- peluruhan history
    end

    rootInCheck = attacked(kingSq[side], 3 - side)
    local moves = E.legalMoves()
    rootN = #moves
    if rootN == 0 then return nil end
    -- urutan awal: tangkapan dulu
    local tmp = {}
    for i, m in ipairs(moves) do
        local s = 0
        if board[m.t] ~= 0 then s = 100 + VO[board[m.t]] * 10 - VO[board[m.f]] end
        if m.p ~= 0 then s = s + 90 end
        tmp[i] = { m = m, s = s }
    end
    table.sort(tmp, function(a, b) return a.s > b.s end)
    for i, x in ipairs(tmp) do rf[i], rt[i], rp[i], rs[i] = x.m.f, x.m.t, x.m.p, 0 end

    bestF, bestT, bestP, bestScore = rf[1], rt[1], rp[1], 0
    if rootN == 1 then
        return { f = bestF, t = bestT, p = bestP, score = 0, depth = 0, nodes = 0, cpu = 0, forced = true }
    end

    local prev = 0
    local doneDepth = 0
    for d = 1, maxDepth do
        if d > 1 then
            local cpuNow = cpuUsed + (os.clock() - sliceStart)
            if cpuNow >= softCpu or (os.clock() - wallStart) >= softWall then break end
        end
        local pbMove = bestF * 128 + bestT
        local alpha, beta, delta = -INF, INF, 28
        if d >= 5 then alpha = prev - delta; beta = prev + delta end
        local score
        while true do
            score = searchRoot(d, alpha, beta)
            if stopped then break end
            if score <= alpha then
                alpha = math.max(-INF, score - delta); delta = delta * 2
                if delta > 400 then alpha = -INF end
            elseif score >= beta then
                beta = math.min(INF, score + delta); delta = delta * 2
                if delta > 400 then beta = INF end
            else break end
            -- langkah terbaik pindah ke depan agar re-search lebih cepat
            for i = 1, rootN do
                if rf[i] == bestF and rt[i] == bestT and rp[i] == bestP then moveToFront(i); break end
            end
        end
        if stopped then break end
        doneDepth = d
        local unstable = (d > 1 and bestF * 128 + bestT ~= pbMove) or (d > 1 and score < prev - 30)
        softCpu = hardCpu * (unstable and 0.8 or 0.45)
        prev = score
        for i = 1, rootN do
            if rf[i] == bestF and rt[i] == bestT and rp[i] == bestP then moveToFront(i); break end
        end
        if onIter then onIter(d, score, bestF, bestT, bestP, nodes, cpuUsed + (os.clock() - sliceStart)) end
        if score >= MATE_BOUND then break end
    end
    local cpu = cpuUsed + (os.clock() - sliceStart)
    return { f = bestF, t = bestT, p = bestP, score = bestScore, depth = doneDepth, nodes = nodes, cpu = cpu }
end

-- PV dari TT (hanya untuk tampilan)
function E.pv(f0, t0, p0, maxLen)
    local out = { { f = f0, t = t0, p = p0 } }
    local made = {}
    makeMove(f0, t0, p0); made[1] = { f0, t0, p0 }
    for _ = 2, (maxLen or 5) do
        local idx = (h1 % TT_SIZE) + 1
        if ttK[idx] ~= h2 or ttM[idx] == 0 then break end
        local m = ttM[idx]
        local f, t, pr = m % 128, math.floor(m / 128) % 128, math.floor(m / 16384)
        local found = false
        for _, mv in ipairs(E.legalMoves()) do
            if mv.f == f and mv.t == t and mv.p == pr then found = true; break end
        end
        if not found then break end
        out[#out + 1] = { f = f, t = t, p = pr }
        makeMove(f, t, pr); made[#made + 1] = { f, t, pr }
    end
    for i = #made, 1, -1 do unmakeMove(made[i][1], made[i][2], made[i][3]) end
    return out
end

function E.clearHash()
    for i = 1, TT_SIZE do ttK[i] = 0; ttD[i] = -1; ttM[i] = 0 end
    for c = 1, 2 do for i = 1, 4160 do HIST[c][i] = 0 end end
    for i = 1, 4160 do CMV[i] = 0 end
end

E._make = function(f, t, p) makeMove(f, t, p) end
E._unmake = function(f, t, p) unmakeMove(f, t, p) end

-- perft untuk pengujian
function E.perft(depth)
    if depth == 0 then return 1 end
    local total = 0
    local us = side
    local n = genMoves(depth, false)
    local lf, lt, lp = LF[depth], LT[depth], LP[depth]
    for i = 1, n do
        makeMove(lf[i], lt[i], lp[i])
        if not attacked(kingSq[us], 3 - us) then
            total = total + E.perft(depth - 1)
        end
        unmakeMove(lf[i], lt[i], lp[i])
    end
    return total
end

-- ── opening book ──────────────────────────────────────
local BOOK = {}
local function bookKey() return h1 * 2097152 + (h2 % 2097152) end

local START_ARR = {}
do
    local s = "RNBQKBNR" .. "PPPPPPPP" .. string.rep(".", 32) .. "pppppppp" .. "rnbqkbnr"
    local map = { P=1,N=2,B=3,R=4,Q=5,K=6,p=9,n=10,b=11,r=12,q=13,k=14 }
    for i = 1, 64 do START_ARR[i] = map[string.sub(s, i, i)] or 0 end
end

local function sqFromName(s)
    local f = string.byte(s, 1) - 96
    local r = tonumber(string.sub(s, 2, 2))
    if not f or not r or f < 1 or f > 8 or r < 1 or r > 8 then return nil end
    return sqOf(f, r)
end

function E.buildBook(lines)
    local bad = {}
    for li, line in ipairs(lines) do
        load({ arr = START_ARR, turn = 1, castle = 15, ep = 0, half = 0 })
        sp = 1; histH1[1] = h1; histH2[1] = h2
        local ok = true
        for tok in string.gmatch(line, "%S+") do
            local f, t = sqFromName(string.sub(tok, 1, 2)), sqFromName(string.sub(tok, 3, 4))
            local found = nil
            if f and t then
                for _, m in ipairs(E.legalMoves()) do
                    if m.f == f and m.t == t and (m.p == 0 or m.p == 5) then found = m; break end
                end
            end
            if not found then bad[#bad + 1] = li .. ":" .. tok; ok = false; break end
            local k = bookKey()
            local mk = f + t * 128
            BOOK[k] = BOOK[k] or {}
            BOOK[k][mk] = (BOOK[k][mk] or 0) + 1
            makeMove(found.f, found.t, found.p)
        end
    end
    return bad
end

-- langkah buku untuk posisi yang sedang dimuat (acak berbobot)
function E.probeBook()
    local e = BOOK[bookKey()]
    if not e then return nil end
    local total = 0
    for _, w in pairs(e) do total = total + w end
    local r = math.random() * total
    for mk, w in pairs(e) do
        r = r - w
        if r <= 0 then return mk % 128, math.floor(mk / 128) end
    end
    return nil
end

return E
end)()
-- ENGINE END
-- ══════════════════════════════════════════════════════
-- OPENING BOOK (teori standar; dibangun ulang dengan engine sendiri
-- sehingga transposisi otomatis dikenali & semua langkah dijamin legal)
-- ══════════════════════════════════════════════════════
local BOOK_LINES = {
    -- 1.e4 e5
    "e2e4 e7e5 g1f3 b8c6 f1b5 a7a6 b5a4 g8f6 e1g1 f8e7 f1e1 b7b5 a4b3 d7d6 c2c3 e8g8 h2h3 c6a5 b3c2 c7c5 d2d4 d8c7",
    "e2e4 e7e5 g1f3 b8c6 f1b5 g8f6 e1g1 f6e4 d2d4 e4d6 b5c6 d7c6 d4e5 d6f5 d1d8 e8d8 b1c3 d8e8 h2h3 h7h6",
    "e2e4 e7e5 g1f3 b8c6 f1b5 a7a6 b5a4 g8f6 e1g1 f6e4 d2d4 b7b5 a4b3 d7d5 d4e5 c8e6 b1d2 e4c5 c2c3 f8e7",
    "e2e4 e7e5 g1f3 b8c6 f1c4 f8c5 c2c3 g8f6 d2d3 d7d6 e1g1 e8g8 f1e1 a7a6",
    "e2e4 e7e5 g1f3 b8c6 f1c4 g8f6 d2d3 f8c5 e1g1 d7d6 c2c3 a7a6 a2a4 c8e6",
    "e2e4 e7e5 g1f3 b8c6 d2d4 e5d4 f3d4 g8f6 d4c6 b7c6 e4e5 d8e7 d1e2 f6d5 c2c4 c8a6 b2b3 g7g6",
    "e2e4 e7e5 g1f3 g8f6 f3e5 d7d6 e5f3 f6e4 d2d4 d6d5 f1d3 f8e7 e1g1 b8c6 f1e1 c8g4",
    "e2e4 e7e5 g1f3 d7d6 d2d4 g8f6 b1c3 b8d7 f1c4 f8e7 e1g1 e8g8",
    -- 1.e4 c5
    "e2e4 c7c5 g1f3 d7d6 d2d4 c5d4 f3d4 g8f6 b1c3 a7a6 c1e3 e7e5 d4b3 c8e6 f2f3 f8e7 d1d2 e8g8 e1c1 b8d7 g2g4 b7b5",
    "e2e4 c7c5 g1f3 d7d6 d2d4 c5d4 f3d4 g8f6 b1c3 a7a6 f1e2 e7e5 d4b3 f8e7 e1g1 e8g8 c1e3 c8e6",
    "e2e4 c7c5 g1f3 b8c6 d2d4 c5d4 f3d4 g8f6 b1c3 e7e5 d4b5 d7d6 c1g5 a7a6 b5a3 b7b5 g5f6 g7f6 c3d5 f6f5",
    "e2e4 c7c5 g1f3 e7e6 d2d4 c5d4 f3d4 a7a6 b1c3 d8c7 f1d3 g8f6 e1g1 b8c6 c1e3 f8e7",
    "e2e4 c7c5 g1f3 e7e6 d2d4 c5d4 f3d4 g8f6 b1c3 d7d6 f1e2 f8e7 e1g1 e8g8 c1e3 a7a6",
    "e2e4 c7c5 c2c3 g8f6 e4e5 f6d5 d2d4 c5d4 g1f3 b8c6 c3d4 d7d6 f1c4 d5b6 c4b3",
    -- 1.e4 e6 / c6 / d5
    "e2e4 e7e6 d2d4 d7d5 b1c3 g8f6 c1g5 f8e7 e4e5 f6d7 g5e7 d8e7 f2f4 e8g8 g1f3 c7c5 d1d2 b8c6",
    "e2e4 e7e6 d2d4 d7d5 b1d2 g8f6 e4e5 f6d7 f1d3 c7c5 c2c3 b8c6 g1e2 c5d4 c3d4 f7f6 e5f6 d7f6 d2f3 f8d6",
    "e2e4 e7e6 d2d4 d7d5 b1c3 f8b4 e4e5 c7c5 a2a3 b4c3 b2c3 g8e7 d1g4 e8g8 f1d3 b8c6",
    "e2e4 c7c6 d2d4 d7d5 b1c3 d5e4 c3e4 c8f5 e4g3 f5g6 h2h4 h7h6 g1f3 b8d7 h4h5 g6h7 f1d3 h7d3 d1d3 e7e6 c1f4 d8a5 c2c3 g8f6",
    "e2e4 c7c6 d2d4 d7d5 e4d5 c6d5 c2c4 g8f6 b1c3 e7e6 g1f3 f8e7 c4d5 f6d5 f1d3 b8c6 e1g1 e8g8",
    "e2e4 d7d5 e4d5 d8d5 b1c3 d5a5 d2d4 g8f6 g1f3 c7c6 f1c4 c8f5 c1d2 e7e6",
    -- 1.d4 d5
    "d2d4 d7d5 c2c4 e7e6 b1c3 g8f6 c1g5 f8e7 e2e3 e8g8 g1f3 b8d7 a1c1 c7c6 f1d3 d5c4 d3c4 f6d5 g5e7 d8e7 e1g1 d5c3 c1c3 e6e5",
    "d2d4 d7d5 c2c4 c7c6 g1f3 g8f6 b1c3 d5c4 a2a4 c8f5 e2e3 e7e6 f1c4 f8b4 e1g1 e8g8 d1e2 b8d7 e3e4 f5g6",
    "d2d4 d7d5 c2c4 d5c4 g1f3 g8f6 e2e3 e7e6 f1c4 c7c5 e1g1 a7a6 d1e2 b7b5 c4b3 c8b7 f1d1 b8d7 b1c3",
    "d2d4 d7d5 g1f3 g8f6 c1f4 e7e6 e2e3 c7c5 c2c3 b8c6 b1d2 f8d6 f4g3 e8g8 f1d3",
    "d2d4 d7d5 c2c4 e7e6 g1f3 g8f6 b1c3 f8e7 c1g5 e8g8 e2e3 h7h6 g5h4 b7b6",
    -- 1.d4 Nf6
    "d2d4 g8f6 c2c4 e7e6 b1c3 f8b4 e2e3 e8g8 f1d3 d7d5 g1f3 c7c5 e1g1 b8c6 a2a3 b4c3 b2c3 d5c4 d3c4 d8c7",
    "d2d4 g8f6 c2c4 g7g6 b1c3 f8g7 e2e4 d7d6 g1f3 e8g8 f1e2 e7e5 e1g1 b8c6 d4d5 c6e7",
    "d2d4 g8f6 c2c4 e7e6 g1f3 b7b6 g2g3 c8b7 f1g2 f8e7 e1g1 e8g8 b1c3 f6e4 d1c2 e4c3 c2c3 c7c5",
    "d2d4 g8f6 c2c4 g7g6 b1c3 d7d5 c4d5 f6d5 e2e4 d5c3 b2c3 f8g7 f1c4 c7c5 g1e2 e8g8",
    -- 1.c4 / 1.Nf3
    "c2c4 e7e5 b1c3 g8f6 g1f3 b8c6 g2g3 d7d5 c4d5 f6d5 f1g2 d5b6 e1g1 f8e7 a2a3 e8g8",
    "c2c4 c7c5 g1f3 g8f6 b1c3 b8c6 g2g3 g7g6 f1g2 f8g7 e1g1 e8g8",
    "g1f3 d7d5 d2d4 g8f6 c1f4 e7e6 e2e3 c7c5 c2c3 b8c6 b1d2 f8d6 f4g3 e8g8 f1d3",
    "g1f3 g8f6 c2c4 g7g6 b1c3 f8g7 e2e4 d7d6 d2d4 e8g8 f1e2 e7e5 e1g1 b8c6",
}

do
    local ok, bad = pcall(Engine.buildBook, BOOK_LINES)
    if not ok then
        warn("[ChessGM] buku pembuka gagal dibuat: " .. tostring(bad))
    elseif #bad > 0 then
        warn("[ChessGM] ada langkah buku tidak legal: " .. table.concat(bad, ", "))
    end
end
-- ══════════════════════════════════════════════════════
-- LAYANAN GAME
-- ══════════════════════════════════════════════════════
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players           = game:GetService("Players")
local TweenService      = game:GetService("TweenService")

local LocalPlayer = Players.LocalPlayer
local PlayerGui   = LocalPlayer:WaitForChild("PlayerGui")

-- Rules hanya dipakai sebagai cadangan pemetaan karakter bidak
local okRules, Rules = pcall(function()
    return require(ReplicatedStorage.MiniGames.Chess.Rules)
end)
if not okRules then Rules = nil end

local ChessService  = ReplicatedStorage.Packages.Knit.Services.ChessService
local TableUpdateRE = ChessService.RE.TableUpdate
local MoveRF        = ChessService.RF.Move

-- ══════════════════════════════════════════════════════
-- PENGATURAN (silakan ubah)
-- cpu   = detik waktu hitung sebenarnya per langkah
-- slice = ms kerja per frame (makin kecil makin mulus, makin lambat)
-- wall  = batas waktu nyata (detik) supaya tidak menggantung
-- ponder= true: engine terus menganalisis saat giliran lawan (lebih kuat, pakai CPU saat menunggu)
-- ══════════════════════════════════════════════════════
local USE_BOOK = true
local PRESETS = {
    { name = "Cepat",    cpu = 0.8, slice = 0.006, wall = 6,  ponder = false },
    { name = "Seimbang", cpu = 2.0, slice = 0.008, wall = 10, ponder = true  },
    { name = "Maks",     cpu = 6.0, slice = 0.010, wall = 26, ponder = true  },
}
local presetIdx = 3   -- 1 Cepat, 2 Seimbang, 3 Maks (bawaan)
local MATE_SCORE, MATE_LIMIT = 30000, 29800

-- ══════════════════════════════════════════════════════
-- HELPER UI
-- ══════════════════════════════════════════════════════
local function hex(r, g, b) return Color3.fromRGB(r, g, b) end

local function makeLabel(parent, text, font, size, color, pos, sz, alignX)
    local l = Instance.new("TextLabel")
    l.Text = text
    l.Font = font or Enum.Font.Gotham
    l.TextSize = size or 12
    l.TextColor3 = color or hex(200, 200, 200)
    l.Position = pos
    l.Size = sz
    l.BackgroundTransparency = 1
    l.TextXAlignment = alignX or Enum.TextXAlignment.Left
    l.TextWrapped = true
    l.Parent = parent
    return l
end

local function makeButton(parent, text, pos, sz, bg, tc, fontSize)
    local b = Instance.new("TextButton")
    b.Text = text
    b.Font = Enum.Font.GothamBold
    b.TextSize = fontSize or 12
    b.Position = pos
    b.Size = sz
    b.BackgroundColor3 = bg or hex(40, 40, 55)
    b.TextColor3 = tc or hex(255, 255, 255)
    b.BorderSizePixel = 0
    b.AutoButtonColor = false
    b.Parent = parent
    Instance.new("UICorner", b).CornerRadius = UDim.new(0, 7)
    return b
end

local FULL_H = 296

local function createUI()
    local old = PlayerGui:FindFirstChild("ChessGM")
    if old then old:Destroy() end

    local sg = Instance.new("ScreenGui")
    sg.Name           = "ChessGM"
    sg.ResetOnSpawn   = false
    sg.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
    sg.DisplayOrder   = 999
    sg.IgnoreGuiInset = true
    sg.Parent         = PlayerGui

    local frame = Instance.new("Frame")
    frame.Name             = "Main"
    frame.Size             = UDim2.new(0, 300, 0, FULL_H)
    frame.Position         = UDim2.new(0, 10, 0.5, -FULL_H / 2)
    frame.BackgroundColor3 = hex(10, 11, 16)
    frame.BorderSizePixel  = 0
    frame.ClipsDescendants = true
    frame.Parent           = sg
    Instance.new("UICorner", frame).CornerRadius = UDim.new(0, 12)
    local stroke = Instance.new("UIStroke", frame)
    stroke.Color     = hex(50, 180, 100)
    stroke.Thickness = 1.5

    local header = Instance.new("Frame")
    header.Name             = "Header"
    header.Size             = UDim2.new(1, 0, 0, 40)
    header.BackgroundColor3 = hex(18, 20, 28)
    header.BorderSizePixel  = 0
    header.Parent           = frame
    Instance.new("UICorner", header).CornerRadius = UDim.new(0, 12)

    makeLabel(header, "♟  GRANDMASTER AI v3", Enum.Font.GothamBold, 14, hex(70, 220, 120),
        UDim2.new(0, 12, 0, 0), UDim2.new(1, -80, 1, 0))
    local btnMin   = makeButton(header, "─", UDim2.new(1, -68, 0, 6), UDim2.new(0, 28, 0, 28), hex(35, 35, 50), hex(180, 180, 200))
    local btnClose = makeButton(header, "✕", UDim2.new(1, -36, 0, 6), UDim2.new(0, 28, 0, 28), hex(160, 40, 40), hex(255, 255, 255))

    local body = Instance.new("Frame")
    body.Name                   = "Body"
    body.Size                   = UDim2.new(1, 0, 1, -40)
    body.Position               = UDim2.new(0, 0, 0, 40)
    body.BackgroundTransparency = 1
    body.Parent                 = frame

    local lblStatus = makeLabel(body, "Menunggu giliran...", Enum.Font.Gotham, 11, hex(130, 130, 160),
        UDim2.new(0, 12, 0, 8), UDim2.new(1, -24, 0, 16))

    local moveBox = Instance.new("Frame")
    moveBox.Size             = UDim2.new(1, -24, 0, 46)
    moveBox.Position         = UDim2.new(0, 12, 0, 28)
    moveBox.BackgroundColor3 = hex(18, 22, 32)
    moveBox.BorderSizePixel  = 0
    moveBox.Parent           = body
    Instance.new("UICorner", moveBox).CornerRadius = UDim.new(0, 8)
    makeLabel(moveBox, "LANGKAH TERBAIK", Enum.Font.GothamBold, 9, hex(70, 120, 90),
        UDim2.new(0, 10, 0, 4), UDim2.new(1, -20, 0, 14))
    local lblMove = makeLabel(moveBox, "—", Enum.Font.GothamBold, 20, hex(60, 230, 120),
        UDim2.new(0, 10, 0, 18), UDim2.new(1, -20, 0, 26))

    local lblInfo = makeLabel(body, "", Enum.Font.Gotham, 10, hex(100, 100, 130),
        UDim2.new(0, 12, 0, 80), UDim2.new(1, -24, 0, 14))
    local lblDepth = makeLabel(body, "", Enum.Font.Gotham, 10, hex(80, 80, 110),
        UDim2.new(0, 12, 0, 96), UDim2.new(1, -24, 0, 14))

    local toggleFrame = Instance.new("Frame")
    toggleFrame.Size             = UDim2.new(0.48, -6, 0, 32)
    toggleFrame.Position         = UDim2.new(0, 12, 0, 116)
    toggleFrame.BackgroundColor3 = hex(18, 22, 32)
    toggleFrame.BorderSizePixel  = 0
    toggleFrame.Parent           = body
    Instance.new("UICorner", toggleFrame).CornerRadius = UDim.new(0, 8)
    makeLabel(toggleFrame, "Auto Move", Enum.Font.Gotham, 11, hex(160, 160, 190),
        UDim2.new(0, 8, 0, 0), UDim2.new(1, -50, 1, 0))
    local btnAuto = makeButton(toggleFrame, "OFF",
        UDim2.new(1, -44, 0.5, -12), UDim2.new(0, 38, 0, 24),
        hex(70, 30, 30), hex(200, 80, 80), 11)

    local btnExec = makeButton(body, "▶  Lakukan Langkah",
        UDim2.new(0.5, 6, 0, 116), UDim2.new(0.5, -18, 0, 32),
        hex(30, 100, 55), hex(255, 255, 255), 12)

    local barBg = Instance.new("Frame")
    barBg.Size             = UDim2.new(1, -24, 0, 4)
    barBg.Position         = UDim2.new(0, 12, 0, 156)
    barBg.BackgroundColor3 = hex(20, 25, 35)
    barBg.BorderSizePixel  = 0
    barBg.Parent           = body
    Instance.new("UICorner", barBg).CornerRadius = UDim.new(1, 0)
    local barFill = Instance.new("Frame")
    barFill.Size             = UDim2.new(0, 0, 1, 0)
    barFill.BackgroundColor3 = hex(60, 200, 100)
    barFill.BorderSizePixel  = 0
    barFill.Parent           = barBg
    Instance.new("UICorner", barFill).CornerRadius = UDim.new(1, 0)

    local evalLabel = makeLabel(body, "Eval: —", Enum.Font.GothamBold, 11, hex(160, 160, 200),
        UDim2.new(0, 12, 0, 166), UDim2.new(1, -24, 0, 16), Enum.TextXAlignment.Center)

    local modeFrame = Instance.new("Frame")
    modeFrame.Size             = UDim2.new(1, -24, 0, 30)
    modeFrame.Position         = UDim2.new(0, 12, 0, 188)
    modeFrame.BackgroundColor3 = hex(18, 22, 32)
    modeFrame.BorderSizePixel  = 0
    modeFrame.Parent           = body
    Instance.new("UICorner", modeFrame).CornerRadius = UDim.new(0, 8)
    makeLabel(modeFrame, "Kekuatan", Enum.Font.Gotham, 11, hex(160, 160, 190),
        UDim2.new(0, 8, 0, 0), UDim2.new(0.5, 0, 1, 0))
    local btnMode = makeButton(modeFrame, PRESETS[presetIdx].name,
        UDim2.new(1, -108, 0.5, -12), UDim2.new(0, 100, 0, 24),
        hex(30, 45, 80), hex(140, 190, 255), 11)

    local colorFrame = Instance.new("Frame")
    colorFrame.Size             = UDim2.new(1, -24, 0, 30)
    colorFrame.Position         = UDim2.new(0, 12, 0, 224)
    colorFrame.BackgroundColor3 = hex(18, 22, 32)
    colorFrame.BorderSizePixel  = 0
    colorFrame.Parent           = body
    Instance.new("UICorner", colorFrame).CornerRadius = UDim.new(0, 8)
    makeLabel(colorFrame, "Warna kamu", Enum.Font.Gotham, 11, hex(160, 160, 190),
        UDim2.new(0, 8, 0, 0), UDim2.new(0.5, 0, 1, 0))
    local btnColor = makeButton(colorFrame, "Auto",
        UDim2.new(1, -108, 0.5, -12), UDim2.new(0, 100, 0, 24),
        hex(45, 45, 60), hex(200, 200, 220), 11)

    return sg, {
        btnColor = btnColor,
        frame = frame, header = header, lblStatus = lblStatus, lblMove = lblMove,
        lblInfo = lblInfo, lblDepth = lblDepth, btnAuto = btnAuto, btnExec = btnExec,
        btnMin = btnMin, btnClose = btnClose, btnMode = btnMode,
        barFill = barFill, evalLabel = evalLabel,
    }
end

local ui, E = createUI()

-- ══════════════════════════════════════════════════════
-- STATE
-- ══════════════════════════════════════════════════════
local alive      = true
local conns      = {}
local detectedColor = nil     -- warna hasil deteksi otomatis (1 putih, 2 hitam)
local colorMode  = 0          -- 0 auto, 1 paksa putih, 2 paksa hitam
local lastDiag   = ""
local token      = 0          -- naik tiap ada posisi baru -> pencarian lama berhenti
local queue      = {}
local workerBusy = false
local thinking   = false
local sending    = false
local autoMove   = false
local minimized  = false
local result     = nil        -- hasil untuk posisi sekarang
local curSig     = nil        -- penanda posisi sekarang
local lastSig    = nil
local lastJob    = nil
local hist1, hist2 = {}, {}   -- hash posisi yang sudah terlihat di partai ini
local lastKey    = nil
local lastFull   = 0

local GREEN, BLUE, AMBER, RED = hex(80, 230, 120), hex(80, 160, 255), hex(160, 140, 60), hex(230, 80, 80)

local function setStatus(text, color)
    if not alive then return end
    E.lblStatus.Text       = text
    E.lblStatus.TextColor3 = color or hex(130, 130, 160)
end

local function setBar(p)
    if alive then E.barFill.Size = UDim2.new(math.clamp(p, 0, 1), 0, 1, 0) end
end

local function setEval(score)
    if not alive then return end
    if not score then
        E.evalLabel.Text = "Eval: —"
        E.evalLabel.TextColor3 = hex(160, 160, 200)
        return
    end
    if math.abs(score) >= MATE_LIMIT then
        local moves = math.ceil((MATE_SCORE - math.abs(score)) / 2)
        if score > 0 then
            E.evalLabel.Text = "♟ Mat dalam " .. moves .. " langkah!"
            E.evalLabel.TextColor3 = hex(80, 255, 120)
        else
            E.evalLabel.Text = "⚠ Lawan mengancam mat dalam " .. moves
            E.evalLabel.TextColor3 = hex(255, 80, 80)
        end
    else
        E.evalLabel.Text = "Eval: " .. string.format("%+.2f", score / 100)
        E.evalLabel.TextColor3 = score > 25 and hex(80, 230, 120) or score < -25 and hex(230, 80, 80) or hex(180, 180, 200)
    end
end

local function setExecIdle()
    if not alive then return end
    E.btnExec.Text = "▶  Lakukan Langkah"
    E.btnExec.BackgroundColor3 = hex(30, 110, 60)
end

-- ══════════════════════════════════════════════════════
-- NOTASI
-- ══════════════════════════════════════════════════════
local FILES = { "a", "b", "c", "d", "e", "f", "g", "h" }
local KIND_NAME = { "Pion", "Kuda", "Gajah", "Benteng", "Ratu", "Raja" }

local function sqName(sq)
    return FILES[(sq - 1) % 8 + 1] .. tostring(math.floor((sq - 1) / 8) + 1)
end

local function moveText(pos, f, t, p)
    local piece = pos.arr[f]
    local kind  = KIND_NAME[piece % 8] or "?"
    local txt   = kind .. "  " .. sqName(f) .. " → " .. sqName(t)
    local info  = {}
    local target = pos.arr[t]
    if target ~= 0 then
        table.insert(info, "Makan " .. (KIND_NAME[target % 8] or "?"))
    elseif piece % 8 == 1 and (t - f) % 8 ~= 0 then
        table.insert(info, "Makan Pion (en passant)")
    end
    if piece % 8 == 6 and math.abs(t - f) == 2 then table.insert(info, "Rokade") end
    if p and p ~= 0 then table.insert(info, "Promosi → Ratu") end
    return txt, table.concat(info, " · ")
end

local function pvText(pos, list)
    local parts = {}
    for i, m in ipairs(list) do
        if i > 4 then break end
        parts[#parts + 1] = sqName(m.f) .. sqName(m.t)
    end
    return table.concat(parts, " ")
end

-- ══════════════════════════════════════════════════════
-- PARSE DATA GAME -> POSISI ENGINE
-- ══════════════════════════════════════════════════════
local function normColor(v)
    if type(v) == "string" then
        local c = string.lower(string.sub(v, 1, 1))
        if c == "w" then return 1 elseif c == "b" then return 2 end
    end
    return nil
end

local function getColor()
    if colorMode ~= 0 then return colorMode end
    return detectedColor
end

local function colorName(c) return c == 1 and "Putih" or c == 2 and "Hitam" or "?" end

local CHAR2PIECE = { P=1, N=2, B=3, R=4, Q=5, K=6, p=9, n=10, b=11, r=12, q=13, k=14 }
local KIND2CODE  = { P=1, N=2, B=3, R=4, Q=5, K=6 }

local function parseData(data)
    local str = data.Board
    if type(str) ~= "string" or #str < 64 then return nil end
    local arr = {}
    for j = 1, 64 do
        local ch   = string.sub(str, j, j)
        local code = CHAR2PIECE[ch]
        if not code and Rules and Rules.Color and Rules.Kind then
            local col, kind = Rules.Color[ch], Rules.Kind[ch]
            if col and KIND2CODE[kind] then code = KIND2CODE[kind] + ((col == "b") and 8 or 0) end
        end
        arr[j] = code or 0
    end
    local cs = data.Castle
    if type(cs) ~= "string" then cs = "KQkq" end
    local c = 0
    if string.find(cs, "K", 1, true) then c = c + 1 end
    if string.find(cs, "Q", 1, true) then c = c + 2 end
    if string.find(cs, "k", 1, true) then c = c + 4 end
    if string.find(cs, "q", 1, true) then c = c + 8 end
    return {
        arr    = arr,
        turn   = normColor(data.Turn) or 1,
        castle = c,
        ep     = tonumber(data.Ep) or 0,
        half   = tonumber(data.Half) or 0,
        full   = tonumber(data.Full) or 1,
    }
end

-- ══════════════════════════════════════════════════════
-- KIRIM LANGKAH (dengan verifikasi & percobaan ulang)
-- ══════════════════════════════════════════════════════
local function isFailure(ret)
    if ret == false then return true end
    if type(ret) == "table" then
        if ret.Success == false or ret.success == false or ret.Ok == false or ret.ok == false then return true end
        if ret.Error ~= nil or ret.error ~= nil then return true end
    end
    return false
end

local function sendMove(res)
    if sending or not alive or not res or res.sig ~= curSig then return end
    sending = true
    local sig = res.sig
    local from, to = res.f, res.t
    local isCastle = (res.pos.arr[from] % 8 == 6) and math.abs(to - from) == 2
    local lastErr = nil

    for attempt = 1, 3 do
        if not alive or curSig ~= sig then break end
        local payload = { From = from, To = to }
        -- percobaan ke-2 untuk rokade: beberapa game memakai "raja ambil benteng"
        if attempt == 2 and isCastle then
            payload.To = (to > from) and (to + 1) or (to - 2)
        end
        if res.p ~= 0 then
            payload.Promotion = "Q"; payload.Promote = "Q"; payload.Promo = "Q"
        end
        setStatus("⟳ Mengirim langkah... (" .. attempt .. "/3)", hex(100, 180, 255))
        local ok, ret = pcall(function() return MoveRF:InvokeServer(payload) end)
        if not ok then
            lastErr = tostring(ret)
        elseif isFailure(ret) then
            lastErr = "ditolak server"
        else
            -- tunggu bukti posisi berubah (update dari server)
            local t0 = os.clock()
            while alive and curSig == sig and os.clock() - t0 < 1.5 do task.wait(0.05) end
            if curSig ~= sig then      -- server sudah memproses; status "giliran lawan" diatur oleh pekerja
                sending = false
                return
            end
            lastErr = "tidak ada konfirmasi"
        end
        task.wait(0.3 * attempt)
    end

    sending = false
    if alive and curSig == sig then
        setStatus("✕ Gagal: " .. tostring(lastErr) .. " — tekan tombol untuk coba lagi", RED)
    end
end

-- ══════════════════════════════════════════════════════
-- PEKERJA: hitung langkah (satu thread, tidak pernah tumpang tindih)
-- ══════════════════════════════════════════════════════
local function onIteration(pos, preset)
    return function(d, score, f, t, p, nodes, cpu)
        if not alive then return end
        local txt, info = moveText(pos, f, t, p)
        E.lblMove.Text  = txt
        E.lblInfo.Text  = info
        E.lblDepth.Text = string.format("Depth %d · %d node · %.1fs", d, nodes, cpu)
        setEval(score)
        setBar(cpu / preset.cpu)
    end
end

local function processJob(job, isLast)
    local pos = job.pos
    local k1, k2 = Engine.prepare(pos)
    local key = k1 .. ":" .. k2

    -- riwayat partai (untuk deteksi pengulangan)
    if pos.full < lastFull or (pos.full == 1 and pos.turn == 1 and pos.half == 0) then
        hist1, hist2, lastKey = {}, {}, nil
    end
    lastFull = pos.full
    if key ~= lastKey then
        hist1[#hist1 + 1], hist2[#hist2 + 1] = k1, k2
        lastKey = key
        if #hist1 > 600 then table.remove(hist1, 1); table.remove(hist2, 1) end
    end

    if not job.myTurn then
        setStatus("⏳ Giliran lawan...", AMBER)
        E.lblMove.Text, E.lblInfo.Text = "—", ""
        E.lblDepth.Text = job.diag or ""
        setEval(nil); setBar(0); setExecIdle()
        -- berpikir di waktu lawan: mengisi tabel transposisi untuk langkah kita berikutnya
        local pre = PRESETS[presetIdx]
        if pre.ponder and isLast and not job.forced then
            Engine.setPosition(pos, hist1, hist2, #hist1 - 1)
            E.lblInfo.Text = "🤔 menganalisis selagi lawan berpikir..."
            Engine.search({
                cpu = 25, wall = 120, slice = 0.004, maxDepth = 30,
                abort = function() return (not alive) or job.token ~= token end,
                yield = function() task.wait() end,
            })
            if alive and job.token == token then E.lblInfo.Text = "" end
        end
        return
    end
    if not isLast then return end
    if result and result.sig == job.sig then return end

    thinking = true
    setStatus("⚙ Menghitung...", BLUE)
    E.lblMove.Text = "..."
    E.lblInfo.Text, E.lblDepth.Text = "", ""
    E.btnExec.Text = "⏳  Menghitung..."
    E.btnExec.BackgroundColor3 = hex(30, 30, 50)
    setBar(0)

    local preset = PRESETS[presetIdx]
    Engine.setPosition(pos, hist1, hist2, #hist1 - 1)

    local res
    local fromBook = false
    if USE_BOOK then
        local bf, bt = Engine.probeBook()
        if bf then res = { f = bf, t = bt, p = 0, score = 0, depth = 0, nodes = 0, cpu = 0 }; fromBook = true end
    end
    if not res then
        res = Engine.search({
            cpu = preset.cpu, wall = preset.wall, slice = preset.slice,
            abort  = function() return (not alive) or job.token ~= token end,
            yield  = function() task.wait() end,
            onIter = onIteration(pos, preset),
        })
    end
    thinking = false
    if not alive or job.token ~= token then return end

    if not res then
        setStatus("⚠ Tidak ada langkah legal (game selesai?)", RED)
        E.lblMove.Text = "—"; setBar(0); setExecIdle()
        return
    end

    local pvStr = ""
    if not fromBook and not res.forced then
        local ok, list = pcall(Engine.pv, res.f, res.t, res.p, 5)
        if ok then pvStr = pvText(pos, list) end
    end

    result = { sig = job.sig, pos = pos, f = res.f, t = res.t, p = res.p, score = res.score }
    local txt, info = moveText(pos, res.f, res.t, res.p)
    E.lblMove.Text = txt
    if fromBook then
        E.lblInfo.Text  = (info ~= "" and (info .. " · ") or "") .. "📖 buku pembuka"
        E.lblDepth.Text = ""
        setEval(nil)
    elseif res.forced then
        E.lblInfo.Text  = (info ~= "" and (info .. " · ") or "") .. "satu-satunya langkah"
        E.lblDepth.Text = ""
        setEval(nil)
    else
        E.lblInfo.Text  = info
        E.lblDepth.Text = string.format("D%d · %dk node · %.1fs · %s", res.depth, math.floor(res.nodes / 1000), res.cpu, pvStr)
        setEval(res.score)
    end
    setBar(1)
    if job.forced then
        setStatus("✓ Hasil dipaksa (untuk sisi yang sedang jalan)", GREEN)
    else
        setStatus("✓ Giliranmu — gerak!", GREEN)
    end
    setExecIdle()

    if autoMove and not job.forced then
        local mine = result
        task.spawn(function()
            task.wait(0.4)
            if alive and autoMove and result == mine then sendMove(mine) end
        end)
    end
end

local function startWorker()
    if workerBusy then return end
    workerBusy = true
    task.spawn(function()
        while alive and #queue > 0 do
            local job = table.remove(queue, 1)
            local ok, err = pcall(processJob, job, #queue == 0)
            if not ok then
                thinking = false
                setStatus("⚠ Error engine: " .. tostring(err), RED)
                setExecIdle()
                warn("[ChessGM] " .. tostring(err))
            end
        end
        workerBusy = false
    end)
end

local function pushJob(pos, myTurn, sig, forced, diag)
    token = token + 1
    local job = { pos = pos, myTurn = myTurn, sig = sig, token = token, forced = forced, diag = diag }
    lastJob = job
    queue[#queue + 1] = job
    startWorker()
end

-- ══════════════════════════════════════════════════════
-- EVENT DARI GAME
-- ══════════════════════════════════════════════════════
conns[#conns + 1] = TableUpdateRE.OnClientEvent:Connect(function(data)
    if not alive or type(data) ~= "table" then return end

    -- 1) kursi kita (urutan UserIds) -> dipakai untuk membaca Colors & Current
    local myUID = LocalPlayer.UserId
    local mySeat = nil
    for i, uid in ipairs(data.UserIds or {}) do
        if uid == myUID then mySeat = i; break end
    end
    if not mySeat then return end              -- kita tidak ikut main (menonton)

    -- 2) warna: dari Colors (toleran huruf besar/kecil), nanti dikalibrasi oleh Current
    local colorsRaw = data.Colors
    local c
    if type(colorsRaw) == "table" then
        c = normColor(colorsRaw[mySeat]) or normColor(colorsRaw[myUID]) or normColor(colorsRaw[tostring(myUID)])
    end
    detectedColor = c or detectedColor or ((mySeat == 1) and 1 or 2)

    local pos = parseData(data)
    if not pos then return end                 -- bukan update papan

    -- 3) data.Current = kursi yang sedang dapat giliran (kalau game mengirimnya)
    local cur = data.Current
    local curKnown, curMine = false, false
    if type(cur) == "number" then
        if cur == mySeat or cur == myUID then
            curKnown, curMine = true, true
        else
            if data.UserIds and data.UserIds[cur] ~= nil then curKnown = true end
            for _, uid in ipairs(data.UserIds or {}) do if uid == cur then curKnown = true end end
        end
    end
    local turnColor = normColor(data.Turn)
    -- kalibrasi: kalau Current bilang giliran kita, warna kita = sisi yang jalan (dan sebaliknya)
    if colorMode == 0 and curKnown and turnColor then
        detectedColor = curMine and turnColor or (3 - turnColor)
    end

    local me = getColor()
    if not me then return end
    local isMyTurn
    if colorMode == 0 and curKnown then isMyTurn = curMine else isMyTurn = (pos.turn == me) end

    lastDiag = string.format("Fase:%s Turn:%s Cur:%s Kamu:%s%s", tostring(data.Phase), tostring(data.Turn),
        tostring(cur), colorName(me), colorMode ~= 0 and " (manual)" or "")

    -- abaikan event ganda untuk posisi yang sama (mis. update timer)
    local sig = table.concat({ tostring(data.Board), tostring(data.Turn), tostring(data.Castle),
        tostring(data.Ep), tostring(data.Half), tostring(me), tostring(cur) }, "|")
    if sig == lastSig then return end
    lastSig = sig
    curSig  = sig
    result  = nil
    print("[ChessGM] update:", lastDiag, "| giliranmu =", tostring(isMyTurn))
    pushJob(pos, isMyTurn, sig, false, lastDiag)
end)

-- ══════════════════════════════════════════════════════
-- DRAG (mouse & sentuh)
-- ══════════════════════════════════════════════════════
local dragging, dragStart, startPos
local function isPointer(inp)
    return inp.UserInputType == Enum.UserInputType.MouseButton1 or inp.UserInputType == Enum.UserInputType.Touch
end
E.header.InputBegan:Connect(function(inp)
    if isPointer(inp) then
        dragging  = true
        dragStart = inp.Position
        startPos  = E.frame.Position
    end
end)
E.header.InputChanged:Connect(function(inp)
    if dragging and (inp.UserInputType == Enum.UserInputType.MouseMovement or inp.UserInputType == Enum.UserInputType.Touch) then
        local d = inp.Position - dragStart
        E.frame.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + d.X, startPos.Y.Scale, startPos.Y.Offset + d.Y)
    end
end)
E.header.InputEnded:Connect(function(inp)
    if isPointer(inp) then dragging = false end
end)

-- ══════════════════════════════════════════════════════
-- TOMBOL
-- ══════════════════════════════════════════════════════
E.btnMin.MouseButton1Click:Connect(function()
    minimized = not minimized
    TweenService:Create(E.frame, TweenInfo.new(0.2, Enum.EasingStyle.Quad), {
        Size = minimized and UDim2.new(0, 300, 0, 40) or UDim2.new(0, 300, 0, FULL_H)
    }):Play()
    E.btnMin.Text = minimized and "□" or "─"
end)

E.btnClose.MouseButton1Click:Connect(function()
    alive = false
    token = token + 1                    -- hentikan pencarian yang sedang berjalan
    for _, c in ipairs(conns) do c:Disconnect() end
    ui:Destroy()
    print("[ChessGM] Dihentikan.")
end)

E.btnAuto.MouseButton1Click:Connect(function()
    autoMove = not autoMove
    if autoMove then
        E.btnAuto.Text, E.btnAuto.TextColor3, E.btnAuto.BackgroundColor3 = "ON", hex(80, 230, 120), hex(25, 70, 45)
        if result and result.sig == curSig and not sending then task.spawn(sendMove, result) end
    else
        E.btnAuto.Text, E.btnAuto.TextColor3, E.btnAuto.BackgroundColor3 = "OFF", hex(200, 80, 80), hex(70, 30, 30)
    end
end)

E.btnColor.MouseButton1Click:Connect(function()
    colorMode = (colorMode + 1) % 3
    E.btnColor.Text = (colorMode == 0) and "Auto" or (colorMode == 1) and "Putih" or "Hitam"
    result = nil
    if lastJob then
        local me = getColor()
        lastSig = nil
        pushJob(lastJob.pos, me ~= nil and lastJob.pos.turn == me, lastJob.sig, false, lastJob.diag)
    end
end)

E.btnMode.MouseButton1Click:Connect(function()
    presetIdx = presetIdx % #PRESETS + 1
    E.btnMode.Text = PRESETS[presetIdx].name
end)

E.btnExec.MouseButton1Click:Connect(function()
    if thinking then
        setStatus("⚙ Masih menghitung...", BLUE)
        return
    end
    if result and result.sig == curSig then
        task.spawn(sendMove, result)
    elseif lastJob then
        local forced = lastJob.pos.turn ~= getColor()
        if forced then
            setStatus("⚠ Dipaksa: menghitung untuk sisi yang sedang jalan...", hex(200, 160, 60))
        else
            setStatus("⟳ Menghitung ulang...", hex(160, 160, 80))
        end
        pushJob(lastJob.pos, true, lastJob.sig, forced, lastJob.diag)
    end
end)

E.btnExec.MouseEnter:Connect(function()
    if not thinking then
        TweenService:Create(E.btnExec, TweenInfo.new(0.1), { BackgroundColor3 = hex(40, 150, 80) }):Play()
    end
end)
E.btnExec.MouseLeave:Connect(function()
    if not thinking then
        TweenService:Create(E.btnExec, TweenInfo.new(0.1), { BackgroundColor3 = hex(30, 110, 60) }):Play()
    end
end)

print("[Chess GM v3] Siap! Engine mandiri aktif (buku pembuka + pencarian berbasis waktu).")
