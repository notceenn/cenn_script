--[[
    Tarik Tambang Auto Perfect (Compact UI)
    - Auto snap ke posisi target (Perfect)
    - Deteksi tim Merah/Kuning (dot warna)
    - UI compact 170x100, draggable, minimize, close, toggle
    - Work PC & Mobile
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local LocalPlayer = Players.LocalPlayer
local PlayerGui = LocalPlayer:WaitForChild("PlayerGui")

-- ===================== CONFIG =====================
local AUTO_ENABLED = true
local MAX_AHEAD_MS = 30 -- ms toleransi snap ke depan
-- ==================================================

-- ============== AMBIL CONTROLLER =================
local Knit
pcall(function()
    Knit = require(ReplicatedStorage:WaitForChild("Packages"):WaitForChild("Knit"))
end)

local controller
if Knit then
    for i = 1, 30 do
        local ok, ctrl = pcall(function()
            return Knit.GetController("TarikTambangController")
        end)
        if ok and ctrl then
            controller = ctrl
            break
        end
        task.wait(0.5)
    end
end

local useController = controller ~= nil
local fallbackTarget = nil
local attemptedTokens = {}
local targetEvent, attemptFunc

if not useController then
    local rs = game:GetService("ReplicatedStorage")
    local serviceFolder = rs:FindFirstChild("TarikTambangService", true)
    if serviceFolder then
        targetEvent = serviceFolder:FindFirstChild("TargetIssued", true)
        attemptFunc = serviceFolder:FindFirstChild("Attempt", true)
    end
    if not (targetEvent and attemptFunc) then
        for _, v in ipairs(rs:GetDescendants()) do
            if v.Name == "TargetIssued" and v:IsA("RemoteEvent") then
                targetEvent = v
            elseif v.Name == "Attempt" and v:IsA("RemoteFunction") then
                attemptFunc = v
            end
        end
    end
    if not (targetEvent and attemptFunc) then
        local errGui = Instance.new("ScreenGui")
        errGui.Name = "TarikAutoError"
        errGui.Parent = PlayerGui
        local lbl = Instance.new("TextLabel")
        lbl.Size = UDim2.new(0, 320, 0, 100)
        lbl.Position = UDim2.new(0.5, -160, 0.5, -50)
        lbl.BackgroundColor3 = Color3.fromRGB(40, 40, 40)
        lbl.TextColor3 = Color3.fromRGB(255, 100, 100)
        lbl.TextScaled = true
        lbl.Text = "TarikAuto: Controller & Remote tidak ditemukan.\nExecutor mungkin membatasi akses."
        lbl.Parent = errGui
        return
    end

    targetEvent.OnClientEvent:Connect(function(token, center, speed, phase)
        if attemptedTokens[token] then return end
        fallbackTarget = {
            token = token,
            center = center,
            speed = speed,
            phase = phase,
            startTime = os.clock()
        }
    end)
end

-- ============== HELPER PERHITUNGAN ==============
local function nextHitTime(realElapsed, speed, phase, center)
    if not speed or speed <= 0 then return nil end
    local posUp = center / 2
    local posDown = 1 - center / 2
    local period = 1 / speed
    local baseUp = (posUp - phase) / speed
    local baseDown = (posDown - phase) / speed

    local function nextT(base)
        local m = math.floor((realElapsed - base) / period) + 1
        local t = base + m * period
        if t <= realElapsed then
            t = t + period
        end
        if t < 0 then
            local k = math.ceil(-t / period)
            t = t + k * period
        end
        return t
    end

    local tUp = nextT(baseUp)
    local tDown = nextT(baseDown)
    return math.min(tUp, tDown)
end

local function getTeam()
    if useController then
        local ok, team = pcall(function()
            return controller:_team()
        end)
        if ok then return team end
    end
    return nil
end

-- ==================== UI =========================
local screenGui = Instance.new("ScreenGui")
screenGui.Name = "TarikAutoUI"
screenGui.ResetOnSpawn = false
screenGui.DisplayOrder = 999
screenGui.Parent = PlayerGui

-- tombol reopen (kecil, kanan atas)
local reopenBtn = Instance.new("TextButton")
reopenBtn.Size = UDim2.fromOffset(34, 34)
reopenBtn.Position = UDim2.new(1, -42, 0, 8)
reopenBtn.Text = "TT"
reopenBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
reopenBtn.BackgroundColor3 = Color3.fromRGB(50, 150, 255)
reopenBtn.TextSize = 13
reopenBtn.Font = Enum.Font.GothamBold
reopenBtn.Visible = false
reopenBtn.Parent = screenGui
Instance.new("UICorner", reopenBtn).CornerRadius = UDim.new(0, 8)

-- frame utama
local mainFrame = Instance.new("Frame")
mainFrame.Name = "MainFrame"
mainFrame.Size = UDim2.fromOffset(170, 100)
mainFrame.Position = UDim2.new(0, 10, 0, 60)
mainFrame.BackgroundColor3 = Color3.fromRGB(25, 25, 28)
mainFrame.BorderSizePixel = 0
mainFrame.ClipsDescendants = true
mainFrame.Active = true
mainFrame.Parent = screenGui
Instance.new("UICorner", mainFrame).CornerRadius = UDim.new(0, 8)

local stroke = Instance.new("UIStroke")
stroke.Color = Color3.fromRGB(70, 70, 80)
stroke.Thickness = 1
stroke.Parent = mainFrame

-- title bar
local titleBar = Instance.new("Frame")
titleBar.Size = UDim2.new(1, 0, 0, 20)
titleBar.BackgroundColor3 = Color3.fromRGB(38, 38, 44)
titleBar.BorderSizePixel = 0
titleBar.Parent = mainFrame

local titleLabel = Instance.new("TextLabel")
titleLabel.Size = UDim2.new(1, -46, 1, 0)
titleLabel.Position = UDim2.new(0, 8, 0, 0)
titleLabel.BackgroundTransparency = 1
titleLabel.Text = "Tarik Auto"
titleLabel.TextColor3 = Color3.fromRGB(220, 220, 220)
titleLabel.TextSize = 11
titleLabel.TextXAlignment = Enum.TextXAlignment.Left
titleLabel.Font = Enum.Font.GothamBold
titleLabel.Parent = titleBar

local minimizeBtn = Instance.new("TextButton")
minimizeBtn.Size = UDim2.fromOffset(20, 20)
minimizeBtn.Position = UDim2.new(1, -42, 0, 0)
minimizeBtn.BackgroundTransparency = 1
minimizeBtn.Text = "—"
minimizeBtn.TextColor3 = Color3.fromRGB(180, 180, 180)
minimizeBtn.TextSize = 12
minimizeBtn.Font = Enum.Font.GothamBold
minimizeBtn.Parent = titleBar

local closeBtn = Instance.new("TextButton")
closeBtn.Size = UDim2.fromOffset(20, 20)
closeBtn.Position = UDim2.new(1, -22, 0, 0)
closeBtn.BackgroundTransparency = 1
closeBtn.Text = "✕"
closeBtn.TextColor3 = Color3.fromRGB(200, 100, 100)
closeBtn.TextSize = 10
closeBtn.Font = Enum.Font.GothamBold
closeBtn.Parent = titleBar

-- content
local content = Instance.new("Frame")
content.Size = UDim2.new(1, 0, 1, -20)
content.Position = UDim2.new(0, 0, 0, 20)
content.BackgroundTransparency = 1
content.Parent = mainFrame

-- toggle
local toggleBtn = Instance.new("TextButton")
toggleBtn.Size = UDim2.new(1, -12, 0, 20)
toggleBtn.Position = UDim2.new(0, 6, 0, 4)
toggleBtn.BackgroundColor3 = AUTO_ENABLED and Color3.fromRGB(50, 180, 80) or Color3.fromRGB(120, 50, 50)
toggleBtn.Text = "AUTO • " .. (AUTO_ENABLED and "ON" or "OFF")
toggleBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
toggleBtn.TextSize = 11
toggleBtn.Font = Enum.Font.GothamBold
toggleBtn.Parent = content
Instance.new("UICorner", toggleBtn).CornerRadius = UDim.new(0, 4)

-- team row (dot + label)
local teamDot = Instance.new("Frame")
teamDot.Size = UDim2.fromOffset(8, 8)
teamDot.Position = UDim2.new(0, 8, 0, 31)
teamDot.BackgroundColor3 = Color3.fromRGB(150, 150, 150)
teamDot.BorderSizePixel = 0
teamDot.Parent = content
Instance.new("UICorner", teamDot).CornerRadius = UDim.new(1, 0)

local teamLabel = Instance.new("TextLabel")
teamLabel.Size = UDim2.new(1, -28, 0, 12)
teamLabel.Position = UDim2.new(0, 20, 0, 29)
teamLabel.BackgroundTransparency = 1
teamLabel.Text = "Detecting..."
teamLabel.TextColor3 = Color3.fromRGB(200, 200, 200)
teamLabel.TextSize = 10
teamLabel.Font = Enum.Font.Gotham
teamLabel.TextXAlignment = Enum.TextXAlignment.Left
teamLabel.Parent = content

-- status row
local statusLabel = Instance.new("TextLabel")
statusLabel.Size = UDim2.new(1, -12, 0, 12)
statusLabel.Position = UDim2.new(0, 6, 0, 45)
statusLabel.BackgroundTransparency = 1
statusLabel.Text = "State: —  •  Target: —"
statusLabel.TextColor3 = Color3.fromRGB(150, 150, 150)
statusLabel.TextSize = 9
statusLabel.Font = Enum.Font.Code
statusLabel.TextXAlignment = Enum.TextXAlignment.Left
statusLabel.Parent = content

-- threshold row
local threshLabel = Instance.new("TextLabel")
threshLabel.Size = UDim2.fromOffset(70, 14)
threshLabel.Position = UDim2.new(0, 6, 0, 62)
threshLabel.BackgroundTransparency = 1
threshLabel.Text = "Ahead (ms):"
threshLabel.TextColor3 = Color3.fromRGB(140, 140, 140)
threshLabel.TextSize = 10
threshLabel.Font = Enum.Font.Gotham
threshLabel.TextXAlignment = Enum.TextXAlignment.Left
threshLabel.Parent = content

local threshBox = Instance.new("TextBox")
threshBox.Size = UDim2.fromOffset(38, 16)
threshBox.Position = UDim2.new(0, 80, 0, 61)
threshBox.BackgroundColor3 = Color3.fromRGB(45, 45, 50)
threshBox.TextColor3 = Color3.fromRGB(255, 255, 255)
threshBox.TextSize = 10
threshBox.Font = Enum.Font.Code
threshBox.Text = tostring(MAX_AHEAD_MS)
threshBox.Parent = content
Instance.new("UICorner", threshBox).CornerRadius = UDim.new(0, 4)

-- drag
local dragging = false
local dragStartPos, dragStartInput
titleLabel.InputBegan:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
        dragging = true
        dragStartPos = mainFrame.Position
        dragStartInput = input.Position
    end
end)
UserInputService.InputChanged:Connect(function(input)
    if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
        local delta = input.Position - dragStartInput
        mainFrame.Position = UDim2.new(
            dragStartPos.X.Scale,
            dragStartPos.X.Offset + delta.X,
            dragStartPos.Y.Scale,
            dragStartPos.Y.Offset + delta.Y
        )
    end
end)
UserInputService.InputEnded:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
        dragging = false
    end
end)

-- minimize / close
local minimized = false
minimizeBtn.MouseButton1Click:Connect(function()
    minimized = not minimized
    content.Visible = not minimized
    mainFrame.Size = minimized and UDim2.fromOffset(170, 20) or UDim2.fromOffset(170, 100)
    minimizeBtn.Text = minimized and "□" or "—"
end)

closeBtn.MouseButton1Click:Connect(function()
    mainFrame.Visible = false
    reopenBtn.Visible = true
end)
reopenBtn.MouseButton1Click:Connect(function()
    mainFrame.Visible = true
    reopenBtn.Visible = false
end)

-- toggle
toggleBtn.MouseButton1Click:Connect(function()
    AUTO_ENABLED = not AUTO_ENABLED
    toggleBtn.Text = "AUTO • " .. (AUTO_ENABLED and "ON" or "OFF")
    toggleBtn.BackgroundColor3 = AUTO_ENABLED and Color3.fromRGB(50, 180, 80) or Color3.fromRGB(120, 50, 50)
end)

-- threshold
threshBox.FocusLost:Connect(function()
    local num = tonumber(threshBox.Text)
    if num and num >= 0 and num <= 200 then
        MAX_AHEAD_MS = num
    end
    threshBox.Text = tostring(MAX_AHEAD_MS)
end)

-- status updater
local lastSnap = 0
task.spawn(function()
    while true do
        task.wait(0.25)

        -- team dot + label
        local team = getTeam()
        if team == "Merah" then
            teamLabel.Text = "Merah"
            teamLabel.TextColor3 = Color3.fromRGB(255, 90, 90)
            teamDot.BackgroundColor3 = Color3.fromRGB(255, 80, 80)
        elseif team == "Kuning" then
            teamLabel.Text = "Kuning"
            teamLabel.TextColor3 = Color3.fromRGB(255, 230, 80)
            teamDot.BackgroundColor3 = Color3.fromRGB(255, 230, 80)
        elseif team then
            teamLabel.Text = tostring(team)
            teamLabel.TextColor3 = Color3.fromRGB(220, 220, 220)
            teamDot.BackgroundColor3 = Color3.fromRGB(220, 220, 220)
        else
            teamLabel.Text = "None" .. (useController and "" or " (fallback)")
            teamLabel.TextColor3 = Color3.fromRGB(130, 130, 130)
            teamDot.BackgroundColor3 = Color3.fromRGB(130, 130, 130)
        end

        -- status ringkas
        local state = "—"
        if useController then
            pcall(function() state = controller:_state() end)
        else
            state = "fallback"
        end
        local hasTarget = (useController and controller._target ~= nil) or (fallbackTarget ~= nil)
        local snapInfo = (os.clock() - lastSnap < 0.5) and " • SNAP!" or ""
        statusLabel.Text = string.format("%s • %s%s", state, hasTarget and "TARGET" or "—", snapInfo)
    end
end)

-- ================= AUTO LOOP =====================
RunService.RenderStepped:Connect(function()
    if not AUTO_ENABLED then return end

    local target
    if useController then
        if not controller._bound or not controller._inMatch then return end
        target = controller._target
    else
        target = fallbackTarget
    end

    if not target then return end
    local speed = target.speed
    local phase = target.phase
    local center = target.center
    if not speed or speed <= 0 or not phase or not center then return end

    local now = os.clock()
    local realElapsed = now - target.startTime
    local tNext = nextHitTime(realElapsed, speed, phase, center)
    if not tNext then return end

    local dt = tNext - realElapsed
    local threshold = MAX_AHEAD_MS / 1000

    if dt <= threshold and dt >= -0.001 then
        if useController then
            target.startTime = now - tNext
            lastSnap = now
            pcall(function()
                controller:Attempt()
            end)
        else
            if attemptedTokens[target.token] then return end
            attemptedTokens[target.token] = true
            lastSnap = now
            pcall(function()
                attemptFunc:InvokeServer(target.token, tNext)
            end)
            fallbackTarget = nil
        end
    end
end)