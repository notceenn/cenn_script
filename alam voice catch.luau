-- GATAA - ALAM VOICE CATCH (Anti-Slip Working + Mobile Compact)
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local VirtualUser = game:GetService("VirtualUser")
local RunService = game:GetService("RunService")
local LocalPlayer = Players.LocalPlayer
local PlayerGui = LocalPlayer:WaitForChild("PlayerGui")

local speedMode = false
local totalCatch = 0
local lastCatchTime = 0
local minimized = false
local antiRagdollEnabled = true

local SELLER_POS  = Vector3.new(641.89, -195.03, -984.25)
local ASONGAN_POS = Vector3.new(683.05, -195.00, -1564.36)

-- ================= ANTI AFK =================
local function setupAntiAfk()
    LocalPlayer.Idled:Connect(function()
        pcall(function()
            VirtualUser:CaptureController()
            VirtualUser:ClickButton2(Vector2.new(0, 0))
        end)
    end)
    task.spawn(function()
        while true do
            task.wait(60)
            pcall(function()
                VirtualUser:CaptureController()
                VirtualUser:ClickButton2(Vector2.new(0, 0))
            end)
        end
    end)
end

-- ================= TELEPORT =================
local function teleportToSeller()
    pcall(function()
        local char = LocalPlayer.Character or LocalPlayer.CharacterAdded:Wait()
        local hrp = char:WaitForChild("HumanoidRootPart", 5)
        if hrp then
            hrp.CFrame = CFrame.new(SELLER_POS + Vector3.new(0, 3, 0))
            print("[TELEPORT] Berhasil ke penjual")
        end
    end)
end

local function teleportToAsongan()
    pcall(function()
        local char = LocalPlayer.Character or LocalPlayer.CharacterAdded:Wait()
        local hrp = char:WaitForChild("HumanoidRootPart", 5)
        if hrp then
            hrp.CFrame = CFrame.new(ASONGAN_POS + Vector3.new(0, 3, 0))
            print("[TELEPORT] Berhasil ke asongan")
        end
    end)
end

-- ================= FORCE CLICK =================
local function forceClick(button)
    if typeof(firesignal) == "function" then
        local ok = pcall(function() firesignal(button.MouseButton1Click) end)
        if ok then return true end
    end
    if typeof(getconnections) == "function" then
        local ok = pcall(function()
            for _, conn in pairs(getconnections(button.MouseButton1Click)) do
                conn:Fire()
            end
        end)
        if ok then return true end
    end
    if typeof(mouse1click) == "function" and typeof(mousemoveabs) == "function" then
        local ok = pcall(function()
            local pos = button.AbsolutePosition
            local size = button.AbsoluteSize
            mousemoveabs(pos.X + size.X / 2, pos.Y + size.Y / 2)
            task.wait()
            mouse1click()
        end)
        if ok then return true end
    end
    local ok = pcall(function()
        local pos = button.AbsolutePosition
        local size = button.AbsoluteSize
        local VIM = game:GetService("VirtualInputManager")
        VIM:SendMouseButtonEvent(pos.X + size.X / 2, pos.Y + size.Y / 2, 0, true, game, 0)
        task.wait()
        VIM:SendMouseButtonEvent(pos.X + size.X / 2, pos.Y + size.Y / 2, 0, false, game, 0)
    end)
    return ok
end

-- ================= HOOK CATCH =================
local hookInstalled = false
local function installHooks()
    if hookInstalled then return end
    hookInstalled = true

    pcall(function()
        local Config = require(ReplicatedStorage.Shared.Config)
        if Config.Animals and Config.Animals.Catch then
            Config.Animals.Catch.AnticipationMin = 2.7
            Config.Animals.Catch.AnticipationMax = 2.8
            Config.Animals.Catch.PostSwingDelay = 0.8
            Config.Animals.Catch.Cooldown = 0.05
        end
    end)

    local oldWait = task.wait
    task.wait = function(duration)
        if speedMode and duration and duration > 0.3 then
            return oldWait(duration * 0.3)
        end
        return oldWait(duration)
    end

    pcall(function()
        local CatchMinigame = require(LocalPlayer.PlayerScripts.Animals.CatchMinigame)
        if CatchMinigame then
            CatchMinigame.Play = function(...) return true end
        end
    end)
end

local function hookCatchCounter()
    pcall(function()
        local Knit = require(ReplicatedStorage.Packages.Knit)
        task.spawn(function()
            task.wait(3)
            local CatchController = Knit.GetController("CatchController")
            if not CatchController then return end
            local oldFinish = CatchController._finishCatch
            CatchController._finishCatch = function(self, minigameResult, redeemResult)
                if type(redeemResult) == "table" and redeemResult.ok == true then
                    totalCatch = totalCatch + 1
                    print("[CATCH] Dapat hewan! Total:", totalCatch)
                end
                return oldFinish(self, minigameResult, redeemResult)
            end
        end)
    end)
end

local function findCatchButton()
    local catchGui = PlayerGui:FindFirstChild("CatchGui")
    if not catchGui then return nil end
    return catchGui:FindFirstChild("CatchButton")
end

local function watchMinigame()
    PlayerGui.ChildAdded:Connect(function(child)
        if not speedMode then return end
        if child.Name == "MinigameGui" then
            task.spawn(function()
                local gameArea = child:FindFirstChild("GameArea")
                local dragonfly = gameArea and gameArea:FindFirstChild("Dragonfly")
                if dragonfly then
                    local clicks = 0
                    while dragonfly.Parent and clicks < 100 and speedMode do
                        forceClick(dragonfly)
                        clicks = clicks + 1
                        task.wait(0.01)
                    end
                end
            end)
        end
    end)
end

local function startCatch()
    task.spawn(function()
        while speedMode do
            pcall(function()
                local currentTime = tick()
                if currentTime - lastCatchTime >= 0.1 then
                    local btn = findCatchButton()
                    if btn and btn.Visible and btn.ImageTransparency < 0.3 then
                        forceClick(btn)
                        lastCatchTime = currentTime
                    end
                end
            end)
            task.wait(0.01)
        end
    end)
end

-- ================= ANTI SLIP INSTANT 0.01s (PERSIS YANG WORK) =================
local antiConn = nil
local stateConn = nil
local lastFix = 0

local function isTilted(root)
    return root and root.CFrame.UpVector.Y < 0.98
end

local function forceUpright(char)
    local hum = char:FindFirstChildOfClass("Humanoid")
    local root = char:FindFirstChild("HumanoidRootPart")
    if not hum or not root or hum.Health <= 0 then return end

    pcall(function()
        -- Reset state/platform seketika
        hum.PlatformStand = false
        hum.Sit = false
        hum.AutoRotate = true

        if hum:GetState() ~= Enum.HumanoidStateType.Running
            and hum:GetState() ~= Enum.HumanoidStateType.Jumping
            and hum:GetState() ~= Enum.HumanoidStateType.Freefall then
            hum:ChangeState(Enum.HumanoidStateType.Running)
        end

        -- Kunci CFrame tetap berdiri tegak (kalau miring)
        if isTilted(root) then
            local pos = root.Position
            local look = root.CFrame.LookVector
            look = Vector3.new(look.X, 0, look.Z)
            if look.Magnitude < 0.01 then look = Vector3.new(1, 0, 0) else look = look.Unit end
            root.CFrame = CFrame.lookAt(pos, pos + look)
        end

        -- Nolkan velocity
        root.AssemblyLinearVelocity = Vector3.new(0, 0, 0)
        root.AssemblyAngularVelocity = Vector3.new(0, 0, 0)
    end)
end

local function disableRagdollStates(hum, disable)
    pcall(function()
        hum:SetStateEnabled(Enum.HumanoidStateType.Ragdoll, not disable)
        hum:SetStateEnabled(Enum.HumanoidStateType.FallingDown, not disable)
        hum:SetStateEnabled(Enum.HumanoidStateType.Physics, not disable)
        hum:SetStateEnabled(Enum.HumanoidStateType.GettingUp, not disable)
    end)
end

-- Bypass PisangService:SetAntiSlip(true) pakai Promise
local function bypassPisang()
    pcall(function()
        local Knit = require(ReplicatedStorage.Packages.Knit)
        task.spawn(function()
            local waited = 0
            while waited < 15 do
                task.wait(1)
                waited = waited + 1
                local ok, svc = pcall(function()
                    return Knit.GetService("PisangService")
                end)
                if ok and svc then
                    local ok2, promise = pcall(function()
                        return svc:SetAntiSlip(true)
                    end)
                    if ok2 and promise then
                        if typeof(promise.andThen) == "function" then
                            promise:andThen(function(res)
                                print("[PISANG] SetAntiSlip response:", res)
                            end):catch(function(err)
                                warn("[PISANG] SetAntiSlip error:", err)
                            end)
                        else
                            print("[PISANG] SetAntiSlip dipanggil (non-promise):", promise)
                        end
                    else
                        warn("[PISANG] Gagal panggil SetAntiSlip:", promise)
                    end
                    break
                end
            end
            if waited >= 15 then
                warn("[PISANG] PisangService tidak ditemukan setelah 15 detik")
            end
        end)
    end)
end

local function setupAntiSlip(char)
    if not char then return end
    local hum = char:WaitForChild("Humanoid", 5)
    if not hum then return end

    if antiRagdollEnabled then
        disableRagdollStates(hum, true)
    end

    -- Instant detect state berubah (0.00s delay)
    if stateConn then stateConn:Disconnect() end
    stateConn = hum.StateChanged:Connect(function(_, newState)
        if not antiRagdollEnabled then return end
        if newState == Enum.HumanoidStateType.Physics
            or newState == Enum.HumanoidStateType.Ragdoll
            or newState == Enum.HumanoidStateType.FallingDown
            or newState == Enum.HumanoidStateType.GettingUp then
            forceUpright(char)
        end
    end)

    -- RenderStepped: koreksi sebelum frame dirender (paling cepat)
    if antiConn then antiConn:Disconnect() end
    antiConn = RunService.RenderStepped:Connect(function()
        if not antiRagdollEnabled then return end
        local c = LocalPlayer.Character
        if not c then return end
        local h = c:FindFirstChildOfClass("Humanoid")
        local r = c:FindFirstChild("HumanoidRootPart")
        if not h or not r or h.Health <= 0 then return end

        if h.PlatformStand or h.Sit or isTilted(r) then
            local now = tick()
            if now - lastFix > 0.01 then -- maksimal tiap 0.01 detik
                lastFix = now
                forceUpright(c)
            end
        end
    end)
end

local function setAntiRagdoll(enabled)
    antiRagdollEnabled = enabled
    local char = LocalPlayer.Character
    if char then
        local hum = char:FindFirstChildOfClass("Humanoid")
        if hum then disableRagdollStates(hum, enabled) end
        if enabled then forceUpright(char) end
    end
    if enabled then
        bypassPisang()
    end
end

-- ================= UI MOBILE COMPACT =================
local oldGui = PlayerGui:FindFirstChild("GataaAlamVoice")
if oldGui then oldGui:Destroy() end

local ScreenGui = Instance.new("ScreenGui")
ScreenGui.Name = "GataaAlamVoice"
ScreenGui.ResetOnSpawn = false
ScreenGui.Parent = PlayerGui

local Frame = Instance.new("Frame")
Frame.Parent = ScreenGui
Frame.BackgroundColor3 = Color3.fromRGB(240, 240, 240)
Frame.BorderSizePixel = 0
Frame.Position = UDim2.new(0.5, -82, 0.5, -88)
Frame.Size = UDim2.new(0, 165, 0, 176)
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
Title.Text = "GATAA · ALAM"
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

local function makeButton(text, yPos, bg, tc)
    local btn = Instance.new("TextButton")
    btn.Parent = Content
    btn.BackgroundColor3 = bg
    btn.Position = UDim2.new(0.05, 0, 0, yPos)
    btn.Size = UDim2.new(0.9, 0, 0, 26)
    btn.Font = Enum.Font.GothamBold
    btn.Text = text
    btn.TextColor3 = tc or Color3.fromRGB(60, 60, 60)
    btn.TextSize = 10
    Instance.new("UICorner", btn).CornerRadius = UDim.new(0, 5)
    return btn
end

local BTNBG   = Color3.fromRGB(230, 230, 230)
local BTNBGON = Color3.fromRGB(80, 80, 80)

local CatchBtn       = makeButton("▶  START CATCH", 2, BTNBG)
local TeleportBtn    = makeButton("⬆  PENJUAL", 30, BTNBG)
local AsonganBtn     = makeButton("🛒  ASONGAN", 58, BTNBG)
local AntiRagdollBtn = makeButton("🛡  ANTI-SLIP: ON", 86, BTNBGON, Color3.fromRGB(255, 255, 255))

local StatusLabel = Instance.new("TextLabel")
StatusLabel.Parent = Content
StatusLabel.BackgroundTransparency = 1
StatusLabel.Position = UDim2.new(0, 0, 0, 114)
StatusLabel.Size = UDim2.new(1, 0, 0, 14)
StatusLabel.Font = Enum.Font.Gotham
StatusLabel.Text = "Total Catch: 0"
StatusLabel.TextColor3 = Color3.fromRGB(130, 130, 130)
StatusLabel.TextSize = 9

local AfkInfo = Instance.new("TextLabel")
AfkInfo.Parent = Content
AfkInfo.BackgroundTransparency = 1
AfkInfo.Position = UDim2.new(0, 0, 0, 128)
AfkInfo.Size = UDim2.new(1, 0, 0, 12)
AfkInfo.Font = Enum.Font.Gotham
AfkInfo.Text = "🛡 Anti-AFK aktif"
AfkInfo.TextColor3 = Color3.fromRGB(160, 160, 160)
AfkInfo.TextSize = 8

task.spawn(function()
    while ScreenGui.Parent do
        StatusLabel.Text = "Total Catch: " .. totalCatch
        task.wait(1)
    end
end)

MinBtn.MouseButton1Click:Connect(function()
    minimized = not minimized
    Content.Visible = not minimized
    if minimized then
        Frame.Size = UDim2.new(0, 165, 0, 24)
        MinBtn.Text = "+"
    else
        Frame.Size = UDim2.new(0, 165, 0, 176)
        MinBtn.Text = "−"
    end
end)

CatchBtn.MouseButton1Click:Connect(function()
    speedMode = not speedMode
    if speedMode then
        installHooks()
        CatchBtn.Text = "⏹  STOP CATCH"
        CatchBtn.BackgroundColor3 = BTNBGON
        CatchBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
        startCatch()
    else
        CatchBtn.Text = "▶  START CATCH"
        CatchBtn.BackgroundColor3 = BTNBG
        CatchBtn.TextColor3 = Color3.fromRGB(60, 60, 60)
    end
end)

TeleportBtn.MouseButton1Click:Connect(teleportToSeller)
AsonganBtn.MouseButton1Click:Connect(teleportToAsongan)

AntiRagdollBtn.MouseButton1Click:Connect(function()
    setAntiRagdoll(not antiRagdollEnabled)
    if antiRagdollEnabled then
        AntiRagdollBtn.Text = "🛡  ANTI-SLIP: ON"
        AntiRagdollBtn.BackgroundColor3 = BTNBGON
        AntiRagdollBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
        print("[ANTI-SLIP] ON")
    else
        AntiRagdollBtn.Text = "🛡  ANTI-SLIP: OFF"
        AntiRagdollBtn.BackgroundColor3 = BTNBG
        AntiRagdollBtn.TextColor3 = Color3.fromRGB(60, 60, 60)
        print("[ANTI-SLIP] OFF")
    end
end)

CloseBtn.MouseButton1Click:Connect(function()
    speedMode = false
    if antiConn then antiConn:Disconnect() end
    if stateConn then stateConn:Disconnect() end
    ScreenGui:Destroy()
end)

-- ================= INIT =================
setupAntiAfk()
watchMinigame()
hookCatchCounter()

local function initChar(char)
    task.wait(1)
    setupAntiSlip(char)
    if antiRagdollEnabled then
        bypassPisang()
    end
end

initChar(LocalPlayer.Character or LocalPlayer.CharacterAdded:Wait())
LocalPlayer.CharacterAdded:Connect(initChar)

print("[GATAA] ALAM VOICE CATCH loaded! (Anti-Slip Working + Mobile Compact)")
