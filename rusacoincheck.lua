-- GATAA · PLAYER LIST (koin, Rusa, teleport)
local Players = game:GetService("Players")
local lp = Players.LocalPlayer
local PlayerGui = lp:WaitForChild("PlayerGui")

-- Anti double-execute
local genv = (getgenv and getgenv()) or _G
if genv.GATAA_PLIST_CLEANUP then pcall(genv.GATAA_PLIST_CLEANUP) end

local conns = {}
local alive = true
local minimized = false
local rows = {}
local savedCF = nil
local FRAME_W, FRAME_H = 210, 260
local UPDATE_EVERY = 3 -- detik antar refresh otomatis

-- ================= DATA =================
local function fmt(n)
    if not n then return "?" end
    if n >= 1e9 then return string.format("%.1fB", n / 1e9) end
    if n >= 1e6 then return string.format("%.1fM", n / 1e6) end
    if n >= 1e3 then return string.format("%.1fK", n / 1e3) end
    return tostring(math.floor(n))
end

local function getCoins(p)
    local v = p:GetAttribute("Coins")
    if type(v) == "number" then return v end
    local ls = p:FindFirstChild("leaderstats")
    local c = ls and (ls:FindFirstChild("Coins") or ls:FindFirstChild("Koin"))
    if c and c:IsA("ValueBase") and type(c.Value) == "number" then return c.Value end
    return nil
end

local function toolCount(t)
    local n = t.Name:match("[xX]%s*(%d+)")
    if n then return tonumber(n) end
    for _, k in ipairs({"Count", "Amount", "Quantity", "Stack"}) do
        local a = t:GetAttribute(k)
        if type(a) == "number" then return a end
    end
    return 1
end

local function getRusa(p)
    -- 1. attribute berisi "rusa"
    for k, v in pairs(p:GetAttributes()) do
        if string.lower(k):find("rusa", 1, true) and type(v) == "number" then return v end
    end
    -- 2. leaderstats
    local ls = p:FindFirstChild("leaderstats")
    if ls then
        for _, c in ipairs(ls:GetChildren()) do
            if c:IsA("ValueBase") and string.lower(c.Name):find("rusa", 1, true) and type(c.Value) == "number" then
                return c.Value
            end
        end
    end
    -- 3. tool di Backpack dan di tangan
    local total, found = 0, false
    for _, holder in ipairs({p:FindFirstChildOfClass("Backpack"), p.Character}) do
        if holder then
            for _, t in ipairs(holder:GetChildren()) do
                if t:IsA("Tool") and string.lower(t.Name):find("rusa", 1, true) then
                    total += toolCount(t)
                    found = true
                end
            end
        end
    end
    return found and total or nil
end

-- ================= UI =================
local old = PlayerGui:FindFirstChild("GataaPlayerList")
if old then old:Destroy() end

local ScreenGui = Instance.new("ScreenGui")
ScreenGui.Name = "GataaPlayerList"
ScreenGui.ResetOnSpawn = false
ScreenGui.Parent = PlayerGui

local Frame = Instance.new("Frame")
Frame.Parent = ScreenGui
Frame.BackgroundColor3 = Color3.fromRGB(240, 240, 240)
Frame.BorderSizePixel = 0
Frame.Position = UDim2.new(0, 10, 0.5, -FRAME_H / 2)
Frame.Size = UDim2.new(0, FRAME_W, 0, FRAME_H)
Frame.Active = true
Frame.Draggable = true
Instance.new("UICorner", Frame).CornerRadius = UDim.new(0, 7)
local stroke = Instance.new("UIStroke", Frame)
stroke.Color = Color3.fromRGB(200, 200, 200)
stroke.Thickness = 1

local TopBar = Instance.new("Frame")
TopBar.Parent = Frame
TopBar.BackgroundColor3 = Color3.fromRGB(225, 225, 225)
TopBar.BorderSizePixel = 0
TopBar.Size = UDim2.new(1, 0, 0, 24)
Instance.new("UICorner", TopBar).CornerRadius = UDim.new(0, 7)

local TopBarFix = Instance.new("Frame")
TopBarFix.Parent = TopBar
TopBarFix.BackgroundColor3 = Color3.fromRGB(225, 225, 225)
TopBarFix.BorderSizePixel = 0
TopBarFix.Position = UDim2.new(0, 0, 0.5, 0)
TopBarFix.Size = UDim2.new(1, 0, 0.5, 0)

local Title = Instance.new("TextLabel")
Title.Parent = TopBar
Title.BackgroundTransparency = 1
Title.Position = UDim2.new(0, 7, 0, 0)
Title.Size = UDim2.new(1, -48, 1, 0)
Title.Font = Enum.Font.GothamBold
Title.Text = "GATAA · PEMAIN"
Title.TextColor3 = Color3.fromRGB(60, 60, 60)
Title.TextSize = 9
Title.TextXAlignment = Enum.TextXAlignment.Left

local MinBtn = Instance.new("TextButton")
MinBtn.Parent = TopBar
MinBtn.BackgroundColor3 = Color3.fromRGB(200, 200, 200)
MinBtn.Position = UDim2.new(1, -40, 0.5, -8)
MinBtn.Size = UDim2.new(0, 16, 0, 16)
MinBtn.Font = Enum.Font.GothamBold
MinBtn.Text = "−"
MinBtn.TextColor3 = Color3.fromRGB(80, 80, 80)
MinBtn.TextSize = 11
Instance.new("UICorner", MinBtn).CornerRadius = UDim.new(1, 0)

local CloseBtn = Instance.new("TextButton")
CloseBtn.Parent = TopBar
CloseBtn.BackgroundColor3 = Color3.fromRGB(220, 90, 90)
CloseBtn.Position = UDim2.new(1, -21, 0.5, -8)
CloseBtn.Size = UDim2.new(0, 16, 0, 16)
CloseBtn.Font = Enum.Font.GothamBold
CloseBtn.Text = "×"
CloseBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
CloseBtn.TextSize = 11
Instance.new("UICorner", CloseBtn).CornerRadius = UDim.new(1, 0)

local Content = Instance.new("Frame")
Content.Parent = Frame
Content.BackgroundTransparency = 1
Content.Position = UDim2.new(0, 0, 0, 26)
Content.Size = UDim2.new(1, 0, 1, -26)

local BackBtn = Instance.new("TextButton")
BackBtn.Parent = Content
BackBtn.BackgroundColor3 = Color3.fromRGB(230, 230, 230)
BackBtn.Position = UDim2.new(0.03, 0, 0, 2)
BackBtn.Size = UDim2.new(0.94, 0, 0, 22)
BackBtn.Font = Enum.Font.GothamBold
BackBtn.Text = "↩  KEMBALI KE POSISI AWAL"
BackBtn.TextColor3 = Color3.fromRGB(60, 60, 60)
BackBtn.TextSize = 9
Instance.new("UICorner", BackBtn).CornerRadius = UDim.new(0, 5)

local List = Instance.new("ScrollingFrame")
List.Parent = Content
List.BackgroundColor3 = Color3.fromRGB(250, 250, 250)
List.BorderSizePixel = 0
List.Position = UDim2.new(0.03, 0, 0, 28)
List.Size = UDim2.new(0.94, 0, 1, -50)
List.ScrollBarThickness = 3
List.CanvasSize = UDim2.new(0, 0, 0, 0)
List.AutomaticCanvasSize = Enum.AutomaticSize.Y
Instance.new("UICorner", List).CornerRadius = UDim.new(0, 5)
local layout = Instance.new("UIListLayout", List)
layout.SortOrder = Enum.SortOrder.LayoutOrder
layout.Padding = UDim.new(0, 3)
local pad = Instance.new("UIPadding", List)
pad.PaddingLeft = UDim.new(0, 3)
pad.PaddingRight = UDim.new(0, 3)
pad.PaddingTop = UDim.new(0, 3)
pad.PaddingBottom = UDim.new(0, 3)

local Status = Instance.new("TextLabel")
Status.Parent = Content
Status.BackgroundTransparency = 1
Status.Position = UDim2.new(0, 0, 1, -20)
Status.Size = UDim2.new(1, 0, 0, 16)
Status.Font = Enum.Font.Gotham
Status.Text = ""
Status.TextColor3 = Color3.fromRGB(100, 100, 100)
Status.TextSize = 9

local function setStatus(t) if Status and Status.Parent then Status.Text = t end end

-- ================= TELEPORT =================
local function getHrp()
    local c = lp.Character
    return c and c:FindFirstChild("HumanoidRootPart")
end

local function tpTo(p)
    if p == lp then return end
    local hrp = getHrp()
    local c = p.Character
    local t = c and c:FindFirstChild("HumanoidRootPart")
    if not hrp or not t then setStatus(p.Name .. " belum ada karakter") return end
    if not savedCF then savedCF = hrp.CFrame end -- simpan posisi awal sekali saja
    hrp.CFrame = CFrame.new(t.Position + Vector3.new(3, 2, 0))
    setStatus("TP ke " .. p.DisplayName)
end

BackBtn.MouseButton1Click:Connect(function()
    local hrp = getHrp()
    if hrp and savedCF then
        hrp.CFrame = savedCF + Vector3.new(0, 1, 0)
        savedCF = nil
        setStatus("Kembali ke posisi awal")
    else
        setStatus("Belum ada posisi tersimpan")
    end
end)

-- ================= BARIS PEMAIN =================
local function makeRow(p)
    local isMe = (p == lp)

    local row = Instance.new("Frame")
    row.BackgroundColor3 = isMe and Color3.fromRGB(222, 228, 240) or Color3.fromRGB(238, 238, 238)
    row.BorderSizePixel = 0
    row.Size = UDim2.new(1, 0, 0, 32)
    row.Parent = List
    Instance.new("UICorner", row).CornerRadius = UDim.new(0, 4)

    local info = Instance.new("TextLabel")
    info.Parent = row
    info.BackgroundTransparency = 1
    info.Position = UDim2.new(0, 5, 0, 0)
    info.Size = UDim2.new(1, -44, 1, 0)
    info.Font = Enum.Font.GothamMedium
    info.TextSize = 9
    info.TextColor3 = Color3.fromRGB(60, 60, 60)
    info.TextXAlignment = Enum.TextXAlignment.Left
    info.TextTruncate = Enum.TextTruncate.AtEnd

    local btn = Instance.new("TextButton")
    btn.Parent = row
    btn.Position = UDim2.new(1, -38, 0.5, -10)
    btn.Size = UDim2.new(0, 34, 0, 20)
    btn.Font = Enum.Font.GothamBold
    btn.TextSize = 8
    Instance.new("UICorner", btn).CornerRadius = UDim.new(0, 4)

    if isMe then
        btn.Text = "KAMU"
        btn.BackgroundColor3 = Color3.fromRGB(215, 215, 215)
        btn.TextColor3 = Color3.fromRGB(120, 120, 120)
        btn.AutoButtonColor = false
    else
        btn.Text = "TP"
        btn.TextSize = 9
        btn.BackgroundColor3 = Color3.fromRGB(225, 225, 225)
        btn.TextColor3 = Color3.fromRGB(40, 40, 40)
        btn.MouseButton1Click:Connect(function() tpTo(p) end)
    end

    rows[p] = {row = row, info = info}
end

local function dropRow(p)
    local r = rows[p]
    if r then r.row:Destroy() rows[p] = nil end
end

local function updateAll()
    local entries = {}
    for _, p in ipairs(Players:GetPlayers()) do
        if not rows[p] then makeRow(p) end
        table.insert(entries, {p = p, rusa = getRusa(p), coins = getCoins(p)})
    end
    table.sort(entries, function(a, b)
        if (a.rusa or -1) ~= (b.rusa or -1) then return (a.rusa or -1) > (b.rusa or -1) end
        return (a.coins or -1) > (b.coins or -1)
    end)
    local n = 0
    for _, e in ipairs(entries) do
        local r = rows[e.p]
        if r then
            local isMe = (e.p == lp)
            if isMe then
                r.row.LayoutOrder = 0 -- dirimu selalu paling atas
            else
                n += 1
                r.row.LayoutOrder = n
            end
            r.info.Text = string.format("%s%s\n🦌 %s  ·  💰 %s",
                e.p.DisplayName, isMe and " (kamu)" or "",
                e.rusa and tostring(e.rusa) or "?", fmt(e.coins))
        end
    end
    if not Status.Text:find("TP") and not Status.Text:find("Kembali") then
        setStatus(n .. " pemain lain")
    end
end

-- ================= TOMBOL & LOOP =================
MinBtn.MouseButton1Click:Connect(function()
    minimized = not minimized
    Content.Visible = not minimized
    Frame.Size = minimized and UDim2.new(0, FRAME_W, 0, 24) or UDim2.new(0, FRAME_W, 0, FRAME_H)
    MinBtn.Text = minimized and "+" or "−"
    if not minimized then task.spawn(function() pcall(updateAll) end) end
end)

local function cleanup()
    alive = false
    for _, c in ipairs(conns) do pcall(function() c:Disconnect() end) end
    conns = {}
    if ScreenGui then ScreenGui:Destroy() end
end
genv.GATAA_PLIST_CLEANUP = cleanup
CloseBtn.MouseButton1Click:Connect(cleanup)

table.insert(conns, Players.PlayerRemoving:Connect(dropRow))

task.spawn(function()
    while alive do
        if not minimized then pcall(updateAll) end
        task.wait(UPDATE_EVERY)
    end
end)

print("[GATAA] Player List aktif")
