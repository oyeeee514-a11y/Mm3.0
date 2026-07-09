local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Camera = workspace.CurrentCamera
local LocalPlayer = Players.LocalPlayer

local Settings = {
    Enabled = false,
    TargetPart = "Head",
    MaxDistance = 200,
    FOV = 300,
    Smoothness = 0.2,
    TeamCheck = true,
    OnlySheriff = true,
    ESP = false
}

local menuOpen = false
local menuColor = Color3.fromRGB(20, 20, 35)
local currentTarget = nil
local espObjects = {}
local playerRoles = {}

-- Функция для получения роли через удалённые события (наиболее надёжный способ)
local function GetRoleFromRemote(player)
    -- Проверяем наличие переменных в игроке
    if player:FindFirstChild("Role") then
        return player.Role.Value
    end
    
    -- Проверяем наличие в ReplicatedStorage
    local roleData = ReplicatedStorage:FindFirstChild("PlayerData")
    if roleData and roleData:FindFirstChild(player.Name) then
        local role = roleData[player.Name]:FindFirstChild("Role")
        if role then
            return role.Value
        end
    end
    
    -- Проверяем наличие в специальных папках (для MM2)
    local murderers = ReplicatedStorage:FindFirstChild("Murderers")
    local sheriffs = ReplicatedStorage:FindFirstChild("Sheriffs")
    
    if murderers and murderers:FindFirstChild(player.Name) then
        return "Murderer"
    end
    if sheriffs and sheriffs:FindFirstChild(player.Name) then
        return "Sheriff"
    end
    
    return nil
end

-- Определение роли с максимальной точностью
local function GetPlayerRole(player)
    if playerRoles[player] then
        return playerRoles[player]
    end
    
    local character = player.Character
    local role = nil
    
    -- 1. Проверяем через удалённые данные
    role = GetRoleFromRemote(player)
    if role then
        playerRoles[player] = role
        return role
    end
    
    -- 2. Проверяем через инструменты в персонаже
    if character then
        local isMurderer = false
        local isSheriff = false
        
        for _, tool in pairs(character:GetChildren()) do
            if tool:IsA("Tool") then
                if tool.Name == "Knife" or tool.Name == "MurdererKnife" then
                    isMurderer = true
                elseif tool.Name == "Gun" or tool.Name == "Pistol" or tool.Name == "SheriffGun" then
                    isSheriff = true
                end
            end
        end
        
        if isMurderer then
            role = "Murderer"
        elseif isSheriff then
            role = "Sheriff"
        end
    end
    
    -- 3. Проверяем через теги (если есть)
    if not role and player:FindFirstChild("leaderstats") then
        local stats = player.leaderstats
        if stats:FindFirstChild("Role") then
            role = stats.Role.Value
        end
    end
    
    -- 4. Проверяем через имя (некоторые сервера используют это)
    if not role and player.Name == "Murderer" then
        role = "Murderer"
    end
    
    -- Если роль не определена, считаем мирным
    if not role then
        role = "Innocent"
    end
    
    playerRoles[player] = role
    return role
end

-- Обновление ролей при смене
local function UpdatePlayerRole(player)
    if not player then return end
    
    -- Получаем новую роль
    local newRole = GetPlayerRole(player)
    local oldRole = playerRoles[player]
    
    if newRole ~= oldRole then
        playerRoles[player] = newRole
        -- Обновляем ESP если включён
        if Settings.ESP then
            CreateESP()
        end
    end
end

-- Перехват выдачи ролей (для моментального определения)
local function HookRoleAssignment()
    -- Отслеживаем изменения в ReplicatedStorage
    if ReplicatedStorage:FindFirstChild("Murderers") then
        ReplicatedStorage.Murderers.ChildAdded:Connect(function(child)
            local player = Players:FindFirstChild(child.Name)
            if player then
                task.wait(0.1)
                UpdatePlayerRole(player)
            end
        end)
    end
    
    if ReplicatedStorage:FindFirstChild("Sheriffs") then
        ReplicatedStorage.Sheriffs.ChildAdded:Connect(function(child)
            local player = Players:FindFirstChild(child.Name)
            if player then
                task.wait(0.1)
                UpdatePlayerRole(player)
            end
        end)
    end
    
    -- Отслеживаем изменения в PlayerData
    local playerData = ReplicatedStorage:FindFirstChild("PlayerData")
    if playerData then
        playerData.ChildAdded:Connect(function(child)
            local player = Players:FindFirstChild(child.Name)
            if player then
                task.wait(0.1)
                UpdatePlayerRole(player)
            end
        end)
    end
end

-- Запускаем перехват ролей
HookRoleAssignment()

local function GetClosestPlayer()
    local closest = nil
    local shortestDist = Settings.FOV
    local screenCenter = Vector2.new(Camera.ViewportSize.X / 2, Camera.ViewportSize.Y / 2)
    
    for _, player in pairs(Players:GetPlayers()) do
        if player == LocalPlayer then continue end
        if not player.Character then continue end
        
        if Settings.OnlySheriff then
            local character = player.Character
            local isSheriff = false
            for _, tool in pairs(character:GetChildren()) do
                if tool:IsA("Tool") and (tool.Name == "Gun" or tool.Name == "Pistol" or tool.Name == "SheriffGun" or tool.Name == "Gun") then
                    isSheriff = true
                    break
                end
            end
            if not isSheriff then continue end
        end
        
        if Settings.TeamCheck and player.Team == LocalPlayer.Team then
            continue
        end
        
        local targetPart = player.Character:FindFirstChild(Settings.TargetPart)
        if not targetPart then 
            targetPart = player.Character:FindFirstChild("Head") or player.Character:FindFirstChild("UpperTorso") or player.Character:FindFirstChild("HumanoidRootPart")
        end
        if not targetPart then continue end
        
        local screenPos, onScreen = Camera:WorldToScreenPoint(targetPart.Position)
        
        if onScreen then
            local dist = (Vector2.new(screenPos.X, screenPos.Y) - screenCenter).Magnitude
            local distance = (Camera.CFrame.Position - targetPart.Position).Magnitude
            
            if dist < shortestDist and distance <= Settings.MaxDistance then
                closest = player
                shortestDist = dist
            end
        end
    end
    return closest
end

local function IsTouchingScreen()
    return UserInputService:GetCurrentInputType() == Enum.UserInputType.Touch
end

RunService.RenderStepped:Connect(function()
    if not Settings.Enabled then 
        currentTarget = nil
        return 
    end
    if not IsTouchingScreen() then return end
    
    local target = GetClosestPlayer()
    if not target or not target.Character then 
        currentTarget = nil
        return 
    end
    
    local targetPart = target.Character:FindFirstChild(Settings.TargetPart)
    if not targetPart then 
        targetPart = target.Character:FindFirstChild("Head") or target.Character:FindFirstChild("UpperTorso") or target.Character:FindFirstChild("HumanoidRootPart")
    end
    if not targetPart then 
        currentTarget = nil
        return 
    end
    
    currentTarget = target
    
    local targetPos = targetPart.Position
    local cameraPos = Camera.CFrame.Position
    
    local lookVector = (targetPos - cameraPos).Unit
    local newCFrame = CFrame.new(cameraPos, cameraPos + lookVector)
    
    if Settings.Smoothness < 1 then
        Camera.CFrame = Camera.CFrame:Lerp(newCFrame, 1 - Settings.Smoothness)
    else
        Camera.CFrame = newCFrame
    end
end)

local function GetRoleColor(player)
    local role = GetPlayerRole(player)
    if role == "Murderer" then return Color3.fromRGB(255, 0, 0) end
    if role == "Sheriff" then return Color3.fromRGB(0, 150, 255) end
    return Color3.fromRGB(0, 255, 0)
end

local function GetRoleEmoji(player)
    local role = GetPlayerRole(player)
    if role == "Murderer" then return "🔪" end
    if role == "Sheriff" then return "⭐" end
    return "👤"
end

local function CreateESP()
    -- Сначала обновляем все роли
    for _, player in pairs(Players:GetPlayers()) do
        if player ~= LocalPlayer then
            UpdatePlayerRole(player)
        end
    end
    
    for _, player in pairs(Players:GetPlayers()) do
        if player == LocalPlayer then continue end
        if not player.Character then continue end
        
        local character = player.Character
        
        if espObjects[player] then
            for _, obj in pairs(espObjects[player]) do
                obj:Destroy()
            end
            espObjects[player] = nil
        end
        
        local espGroup = {}
        local color = GetRoleColor(player)
        
        local head = character:FindFirstChild("Head")
        local torso = character:FindFirstChild("UpperTorso") or character:FindFirstChild("Torso")
        local humanoidRoot = character:FindFirstChild("HumanoidRootPart")
        
        if humanoidRoot then
            local rootBox = Instance.new("BoxHandleAdornment")
            rootBox.Size = Vector3.new(2, 4.5, 1.5)
            rootBox.Adornee = humanoidRoot
            rootBox.Color3 = color
            rootBox.Transparency = 0.5
            rootBox.ZIndex = 0
            rootBox.AlwaysOnTop = true
            rootBox.Parent = humanoidRoot
            table.insert(espGroup, rootBox)
        end
        
        if head then
            local headBox = Instance.new("BoxHandleAdornment")
            headBox.Size = head.Size + Vector3.new(0.3, 0.3, 0.3)
            headBox.Adornee = head
            headBox.Color3 = color
            headBox.Transparency = 0.4
            headBox.ZIndex = 0
            headBox.AlwaysOnTop = true
            headBox.Parent = head
            table.insert(espGroup, headBox)
        end
        
        if torso then
            local torsoBox = Instance.new("BoxHandleAdornment")
            torsoBox.Size = torso.Size + Vector3.new(0.3, 0.3, 0.3)
            torsoBox.Adornee = torso
            torsoBox.Color3 = color
            torsoBox.Transparency = 0.5
            torsoBox.ZIndex = 0
            torsoBox.AlwaysOnTop = true
            torsoBox.Parent = torso
            table.insert(espGroup, torsoBox)
        end
        
        local leftArm = character:FindFirstChild("LeftArm")
        local rightArm = character:FindFirstChild("RightArm")
        local leftLeg = character:FindFirstChild("LeftLeg")
        local rightLeg = character:FindFirstChild("RightLeg")
        
        if leftArm then
            local armBox = Instance.new("BoxHandleAdornment")
            armBox.Size = leftArm.Size + Vector3.new(0.2, 0.2, 0.2)
            armBox.Adornee = leftArm
            armBox.Color3 = color
            armBox.Transparency = 0.6
            armBox.ZIndex = 0
            armBox.AlwaysOnTop = true
            armBox.Parent = leftArm
            table.insert(espGroup, armBox)
        end
        
        if rightArm then
            local armBox = Instance.new("BoxHandleAdornment")
            armBox.Size = rightArm.Size + Vector3.new(0.2, 0.2, 0.2)
            armBox.Adornee = rightArm
            armBox.Color3 = color
            armBox.Transparency = 0.6
            armBox.ZIndex = 0
            armBox.AlwaysOnTop = true
            armBox.Parent = rightArm
            table.insert(espGroup, armBox)
        end
        
        if leftLeg then
            local legBox = Instance.new("BoxHandleAdornment")
            legBox.Size = leftLeg.Size + Vector3.new(0.2, 0.2, 0.2)
            legBox.Adornee = leftLeg
            legBox.Color3 = color
            legBox.Transparency = 0.6
            legBox.ZIndex = 0
            legBox.AlwaysOnTop = true
            legBox.Parent = leftLeg
            table.insert(espGroup, legBox)
        end
        
        if rightLeg then
            local legBox = Instance.new("BoxHandleAdornment")
            legBox.Size = rightLeg.Size + Vector3.new(0.2, 0.2, 0.2)
            legBox.Adornee = rightLeg
            legBox.Color3 = color
            legBox.Transparency = 0.6
            legBox.ZIndex = 0
            legBox.AlwaysOnTop = true
            legBox.Parent = rightLeg
            table.insert(espGroup, legBox)
        end
        
        local nameBillboard = Instance.new("BillboardGui")
        nameBillboard.Size = UDim2.new(0, 200, 0, 50)
        nameBillboard.Adornee = humanoidRoot or head or torso
        nameBillboard.AlwaysOnTop = true
        nameBillboard.StudsOffset = Vector3.new(0, 3, 0)
        nameBillboard.Parent = humanoidRoot or head or torso
        
        local nameFrame = Instance.new("Frame")
        nameFrame.Size = UDim2.new(1, 0, 1, 0)
        nameFrame.BackgroundColor3 = color
        nameFrame.BackgroundTransparency = 0.3
        nameFrame.BorderSizePixel = 0
        nameFrame.Parent = nameBillboard
        
        local nameCorner = Instance.new("UICorner")
        nameCorner.CornerRadius = UDim.new(0, 8)
        nameCorner.Parent = nameFrame
        
        local roleText = Instance.new("TextLabel")
        roleText.Size = UDim2.new(1, 0, 0.5, 0)
        roleText.Position = UDim2.new(0, 0, 0, 0)
        roleText.BackgroundTransparency = 1
        local role = GetPlayerRole(player)
        roleText.Text = GetRoleEmoji(player).." "..role
        roleText.TextColor3 = Color3.fromRGB(255, 255, 255)
        roleText.TextSize = 16
        roleText.Font = Enum.Font.GothamBold
        roleText.TextStrokeTransparency = 0.3
        roleText.Parent = nameFrame
        
        local nameText = Instance.new("TextLabel")
        nameText.Size = UDim2.new(1, 0, 0.5, 0)
        nameText.Position = UDim2.new(0, 0, 0.5, 0)
        nameText.BackgroundTransparency = 1
        nameText.Text = player.Name
        nameText.TextColor3 = Color3.fromRGB(255, 255, 255)
        nameText.TextSize = 14
        nameText.Font = Enum.Font.Gotham
        nameText.TextStrokeTransparency = 0.3
        nameText.Parent = nameFrame
        
        table.insert(espGroup, nameBillboard)
        
        espObjects[player] = espGroup
    end
end

local function UpdateESP()
    for player, espGroup in pairs(espObjects) do
        if not player or not player.Character then
            for _, obj in pairs(espGroup) do
                obj:Destroy()
            end
            espObjects[player] = nil
        else
            -- Обновляем роль игрока
            UpdatePlayerRole(player)
            
            local color = GetRoleColor(player)
            local role = GetPlayerRole(player)
            
            for _, obj in pairs(espGroup) do
                if obj:IsA("BoxHandleAdornment") then
                    obj.Color3 = color
                elseif obj:IsA("BillboardGui") then
                    local frame = obj:FindFirstChildWhichIsA("Frame")
                    if frame then
                        frame.BackgroundColor3 = color
                        local roleLabel = frame:FindFirstChildWhichIsA("TextLabel")
                        if roleLabel then
                            roleLabel.Text = GetRoleEmoji(player).." "..role
                        end
                    end
                end
            end
        end
    end
end

local function ClearESP()
    for _, espGroup in pairs(espObjects) do
        for _, obj in pairs(espGroup) do
            obj:Destroy()
        end
    end
    espObjects = {}
end

-- Отслеживаем новых игроков и выдачу ролей
Players.PlayerAdded:Connect(function(player)
    -- Ждём появления персонажа
    player.CharacterAdded:Connect(function()
        if Settings.ESP then
            task.wait(0.3)
            UpdatePlayerRole(player)
            CreateESP()
        end
    end)
    
    -- Отслеживаем изменения в игроке (появление роли)
    player.ChildAdded:Connect(function(child)
        if child.Name == "Role" or child.Name == "PlayerData" then
            task.wait(0.1)
            UpdatePlayerRole(player)
            if Settings.ESP then
                CreateESP()
            end
        end
    end)
end)

Players.PlayerRemoving:Connect(function(player)
    if espObjects[player] then
        for _, obj in pairs(espObjects[player]) do
            obj:Destroy()
        end
        espObjects[player] = nil
    end
    playerRoles[player] = nil
end)

-- Периодическая проверка ролей
RunService.RenderStepped:Connect(function()
    if Settings.ESP then
        UpdateESP()
    end
end)

-- Дополнительная проверка при смене инструментов
local function CheckToolChange(player)
    if not player or player == LocalPlayer then return end
    task.wait(0.2)
    UpdatePlayerRole(player)
    if Settings.ESP then
        CreateESP()
    end
end

-- Отслеживаем изменения в инвентаре персонажа
for _, player in pairs(Players:GetPlayers()) do
    if player ~= LocalPlayer and player.Character then
        player.Character.ChildAdded:Connect(function(child)
            if child:IsA("Tool") then
                CheckToolChange(player)
            end
        end)
    end
end

local function CreateMenu()
    local screenGui = Instance.new("ScreenGui")
    screenGui.Parent = LocalPlayer.PlayerGui
    screenGui.Name = "AimMenu"
    screenGui.ResetOnSpawn = false
    
    local mainFrame = Instance.new("Frame")
    mainFrame.Size = UDim2.new(0, 400, 0, 500)
    mainFrame.Position = UDim2.new(0.5, -200, 0.5, -250)
    mainFrame.BackgroundColor3 = menuColor
    mainFrame.BackgroundTransparency = 0.05
    mainFrame.BorderSizePixel = 0
    mainFrame.Active = true
    mainFrame.Draggable = true
    mainFrame.Visible = false
    mainFrame.Parent = screenGui
    
    local corner = Instance.new("UICorner")
    corner.CornerRadius = UDim.new(0, 16)
    corner.Parent = mainFrame
    
    local stroke = Instance.new("UIStroke")
    stroke.Color = Color3.fromRGB(255, 200, 50)
    stroke.Thickness = 1.5
    stroke.Transparency = 0.5
    stroke.Parent = mainFrame
    
    local title = Instance.new("TextLabel")
    title.Size = UDim2.new(1, 0, 0, 50)
    title.Position = UDim2.new(0, 0, 0, 0)
    title.BackgroundColor3 = Color3.fromRGB(255, 200, 50)
    title.BackgroundTransparency = 0.3
    title.BorderSizePixel = 0
    title.Text = "🔫 MM2 AIM ASSIST"
    title.TextColor3 = Color3.fromRGB(255, 255, 255)
    title.TextSize = 24
    title.Font = Enum.Font.GothamBold
    title.Parent = mainFrame
    
    local titleCorner = Instance.new("UICorner")
    titleCorner.CornerRadius = UDim.new(0, 16)
    titleCorner.Parent = title
    
    local closeBtn = Instance.new("TextButton")
    closeBtn.Size = UDim2.new(0, 35, 0, 35)
    closeBtn.Position = UDim2.new(1, -42, 0, 7)
    closeBtn.BackgroundColor3 = Color3.fromRGB(255, 50, 50)
    closeBtn.BackgroundTransparency = 0.7
    closeBtn.BorderSizePixel = 0
    closeBtn.Text = "✕"
    closeBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
    closeBtn.TextSize = 18
    closeBtn.Font = Enum.Font.GothamBold
    closeBtn.Parent = mainFrame
    
    local closeCorner = Instance.new("UICorner")
    closeCorner.CornerRadius = UDim.new(1, 0)
    closeCorner.Parent = closeBtn
    
    local container = Instance.new("ScrollingFrame")
    container.Size = UDim2.new(1, -20, 0, 420)
    container.Position = UDim2.new(0, 10, 0, 60)
    container.BackgroundTransparency = 1
    container.BorderSizePixel = 0
    container.CanvasSize = UDim2.new(0, 0, 0, 600)
    container.ScrollBarThickness = 4
    container.Parent = mainFrame
    
    local function createToggle(yPos, labelText, getValue, setValue)
        local frame = Instance.new("Frame")
        frame.Size = UDim2.new(1, 0, 0, 45)
        frame.Position = UDim2.new(0, 0, 0, yPos)
        frame.BackgroundTransparency = 1
        frame.Parent = container
        
        local label = Instance.new("TextLabel")
        label.Size = UDim2.new(0, 200, 1, 0)
        label.Position = UDim2.new(0, 0, 0, 0)
        label.BackgroundTransparency = 1
        label.Text = labelText
        label.TextColor3 = Color3.fromRGB(220, 220, 240)
        label.TextSize = 17
        label.TextXAlignment = Enum.TextXAlignment.Left
        label.Font = Enum.Font.Gotham
        label.Parent = frame
        
        local toggleBtn = Instance.new("TextButton")
        toggleBtn.Size = UDim2.new(0, 60, 0, 30)
        toggleBtn.Position = UDim2.new(1, -70, 0.5, -15)
        toggleBtn.BackgroundColor3 = getValue() and Color3.fromRGB(0, 220, 100) or Color3.fromRGB(70, 70, 90)
        toggleBtn.BorderSizePixel = 0
        toggleBtn.Text = ""
        toggleBtn.Parent = frame
        
        local toggleCorner = Instance.new("UICorner")
        toggleCorner.CornerRadius = UDim.new(1, 0)
        toggleCorner.Parent = toggleBtn
        
        local indicator = Instance.new("Frame")
        indicator.Size = UDim2.new(0, 24, 0, 24)
        indicator.Position = getValue() and UDim2.new(1, -28, 0.5, -12) or UDim2.new(0, 4, 0.5, -12)
        indicator.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
        indicator.BackgroundTransparency = 0.3
        indicator.BorderSizePixel = 0
        indicator.Parent = toggleBtn
        
        local indCorner = Instance.new("UICorner")
        indCorner.CornerRadius = UDim.new(1, 0)
        indCorner.Parent = indicator
        
        toggleBtn.MouseButton1Click:Connect(function()
            setValue(not getValue())
            toggleBtn.BackgroundColor3 = getValue() and Color3.fromRGB(0, 220, 100) or Color3.fromRGB(70, 70, 90)
            local targetPos = getValue() and UDim2.new(1, -28, 0.5, -12) or UDim2.new(0, 4, 0.5, -12)
            TweenService:Create(indicator, TweenInfo.new(0.2), {Position = targetPos}):Play()
            if labelText == "ESP" then
                if getValue() then
                    -- При включении ESP сразу обновляем все роли
                    for _, player in pairs(Players:GetPlayers()) do
                        if player ~= LocalPlayer then
                            UpdatePlayerRole(player)
                        end
                    end
                    CreateESP()
                else
                    ClearESP()
                end
            end
        end)
        
        return toggleBtn
    end
    
    local function createSlider(yPos, labelText, minVal, maxVal, getValue, setValue, format)
        local frame = Instance.new("Frame")
        frame.Size = UDim2.new(1, 0, 0, 50)
        frame.Position = UDim2.new(0, 0, 0, yPos)
        frame.BackgroundTransparency = 1
        frame.Parent = container
        
        local label = Instance.new("TextLabel")
        label.Size = UDim2.new(0, 150, 1, 0)
        label.Position = UDim2.new(0, 0, 0, 0)
        label.BackgroundTransparency = 1
        label.Text = labelText
        label.TextColor3 = Color3.fromRGB(220, 220, 240)
        label.TextSize = 16
        label.TextXAlignment = Enum.TextXAlignment.Left
        label.Font = Enum.Font.Gotham
        label.Parent = frame
        
        local valueLabel = Instance.new("TextLabel")
        valueLabel.Size = UDim2.new(0, 60, 1, 0)
        valueLabel.Position = UDim2.new(0, 155, 0, 0)
        valueLabel.BackgroundTransparency = 1
        valueLabel.Text = format and format(getValue()) or tostring(getValue())
        valueLabel.TextColor3 = Color3.fromRGB(255, 200, 50)
        valueLabel.TextSize = 16
        valueLabel.Font = Enum.Font.GothamBold
        valueLabel.Parent = frame
        
        local slider = Instance.new("Frame")
        slider.Size = UDim2.new(0, 120, 0, 5)
        slider.Position = UDim2.new(1, -130, 0.5, -2.5)
        slider.BackgroundColor3 = Color3.fromRGB(50, 50, 70)
        slider.BorderSizePixel = 0
        slider.Parent = frame
        
        local sliderCorner = Instance.new("UICorner")
        sliderCorner.CornerRadius = UDim.new(1, 0)
        sliderCorner.Parent = slider
        
        local fill = Instance.new("Frame")
        fill.Size = UDim2.new((getValue() - minVal) / (maxVal - minVal), 0, 1, 0)
        fill.BackgroundColor3 = Color3.fromRGB(255, 200, 50)
        fill.BorderSizePixel = 0
        fill.Parent = slider
        
        local fillCorner = Instance.new("UICorner")
        fillCorner.CornerRadius = UDim.new(1, 0)
        fillCorner.Parent = fill
        
        local dragBtn = Instance.new("TextButton")
        dragBtn.Size = UDim2.new(0, 18, 0, 18)
        dragBtn.Position = UDim2.new((getValue() - minVal) / (maxVal - minVal), -9, 0.5, -9)
        dragBtn.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
        dragBtn.BackgroundTransparency = 0.2
        dragBtn.BorderSizePixel = 0
        dragBtn.Text = ""
        dragBtn.Parent = slider
        
        local dragCorner = Instance.new("UICorner")
        dragCorner.CornerRadius = UDim.new(1, 0)
        dragCorner.Parent = dragBtn
        
        local dragging = false
        
        dragBtn.InputBegan:Connect(function(input)
            if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
                dragging = true
            end
        end)
        
        dragBtn.InputEnded:Connect(function(input)
            if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
                dragging = false
            end
        end)
        
        UserInputService.InputChanged:Connect(function(input)
            if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
                local mousePos = UserInputService:GetMouseLocation()
                local sliderPos = slider.AbsolutePosition
                local sliderSize = slider.AbsoluteSize.X
                
                local percent = math.clamp((mousePos.X - sliderPos.X) / sliderSize, 0, 1)
                local value = math.round(minVal + (maxVal - minVal) * percent)
                
                setValue(value)
                valueLabel.Text = format and format(value) or tostring(value)
                fill.Size = UDim2.new(percent, 0, 1, 0)
                dragBtn.Position = UDim2.new(percent, -9, 0.5, -9)
            end
        end)
        
        return dragBtn
    end
    
    local function createDropdown(yPos, labelText, options, getValue, setValue)
        local frame = Instance.new("Frame")
        frame.Size = UDim2.new(1, 0, 0, 50)
        frame.Position = UDim2.new(0, 0, 0, yPos)
        frame.BackgroundTransparency = 1
        frame.Parent = container
        
        local label = Instance.new("TextLabel")
        label.Size = UDim2.new(0, 150, 1, 0)
        label.Position = UDim2.new(0, 0, 0, 0)
        label.BackgroundTransparency = 1
        label.Text = labelText
        label.TextColor3 = Color3.fromRGB(220, 220, 240)
        label.TextSize = 16
        label.TextXAlignment = Enum.TextXAlignment.Left
        label.Font = Enum.Font.Gotham
        label.Parent = frame
        
        local dropdownBtn = Instance.new("TextButton")
        dropdownBtn.Size = UDim2.new(0, 120, 0, 30)
        dropdownBtn.Position = UDim2.new(1, -130, 0.5, -15)
        dropdownBtn.BackgroundColor3 = Color3.fromRGB(50, 50, 70)
        dropdownBtn.BorderSizePixel = 0
        dropdownBtn.Text = getValue()
        dropdownBtn.TextColor3 = Color3.fromRGB(255, 200, 50)
        dropdownBtn.TextSize = 16
        dropdownBtn.Font = Enum.Font.GothamBold
        dropdownBtn.Parent = frame
        
        local dropdownCorner = Instance.new("UICorner")
        dropdownCorner.CornerRadius = UDim.new(0, 8)
        dropdownCorner.Parent = dropdownBtn
        
        local isOpen = false
        local optionFrame = Instance.new("Frame")
        optionFrame.Size = UDim2.new(0, 120, 0, #options * 35)
        optionFrame.Position = UDim2.new(1, -130, 0, 30)
        optionFrame.BackgroundColor3 = Color3.fromRGB(40, 40, 60)
        optionFrame.BorderSizePixel = 0
        optionFrame.Visible = false
        optionFrame.Parent = frame
        
        local optionCorner = Instance.new("UICorner")
        optionCorner.CornerRadius = UDim.new(0, 8)
        optionCorner.Parent = optionFrame
        
        for i, option in pairs(options) do
            local btn = Instance.new("TextButton")
            btn.Size = UDim2.new(1, 0, 0, 35)
            btn.Position = UDim2.new(0, 0, 0, (i-1) * 35)
            btn.BackgroundColor3 = Color3.fromRGB(40, 40, 60)
            btn.BackgroundTransparency = 0.3
            btn.BorderSizePixel = 0
            btn.Text = option
            btn.TextColor3 = Color3.fromRGB(255, 255, 255)
            btn.TextSize = 16
            btn.Font = Enum.Font.Gotham
            btn.Parent = optionFrame
            
            btn.MouseButton1Click:Connect(function()
                setValue(option)
                dropdownBtn.Text = option
                isOpen = false
                optionFrame.Visible = false
            end)
        end
        
        dropdownBtn.MouseButton1Click:Connect(function()
            isOpen = not isOpen
            optionFrame.Visible = isOpen
        end)
        
        return dropdownBtn
    end
    
    local aimToggle = createToggle(0, "Silent Aim", function() return Settings.Enabled end, function(v) Settings.Enabled = v end)
    local espToggle = createToggle(50, "ESP", function() return Settings.ESP end, function(v) Settings.ESP = v end)
    local sheriffToggle = createToggle(100, "Only Sheriff", function() return Settings.OnlySheriff end, function(v) Settings.OnlySheriff = v end)
    local teamToggle = createToggle(150, "Team Check", function() return Settings.TeamCheck end, function(v) Settings.TeamCheck = v end)
    local targetDropdown = createDropdown(205, "Target Part", {"Head", "UpperTorso", "HumanoidRootPart"}, function() return Settings.TargetPart end, function(v) Settings.TargetPart = v end)
    local fovSlider = createSlider(260, "FOV", 50, 500, function() return Settings.FOV end, function(v) Settings.FOV = v end)
    local smoothSlider = createSlider(315, "Smoothness", 0, 10, function() return Settings.Smoothness * 10 end, function(v) Settings.Smoothness = v / 10 end)
    local distSlider = createSlider(370, "Max Distance", 50, 500, function() return Settings.MaxDistance end, function(v) Settings.MaxDistance = v end)
    
    local menuBtn = Instance.new("TextButton")
    menuBtn.Size = UDim2.new(0, 60, 0, 60)
    menuBtn.Position = UDim2.new(0, 10, 1, -70)
    menuBtn.BackgroundColor3 = Color3.fromRGB(255, 200, 50)
    menuBtn.BackgroundTransparency = 0.2
    menuBtn.BorderSizePixel = 0
    menuBtn.Text = "🔫"
    menuBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
    menuBtn.TextSize = 30
    menuBtn.Font = Enum.Font.GothamBold
    menuBtn.Parent = screenGui
    
    local menuCorner = Instance.new("UICorner")
    menuCorner.CornerRadius = UDim.new(1, 0)
    menuCorner.Parent = menuBtn
    
    local isDragging = false
    local dragStart = nil
    local startPos = nil
    
    menuBtn.MouseButton1Click:Connect(function()
        if not isDragging then
            menuOpen = not menuOpen
            mainFrame.Visible = menuOpen
        end
    end)
    
    menuBtn.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            isDragging = false
            dragStart = input.Position
            startPos = menuBtn.Position
        end
    end)
    
    UserInputService.InputChanged:Connect(function(input)
        if menuBtn.Active and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
            if dragStart then
                local delta = input.Position - dragStart
                if delta.Magnitude > 10 then
                    isDragging = true
                end
                
                if isDragging then
                    menuBtn.Position = UDim2.new(
                        startPos.X.Scale,
                        startPos.X.Offset + delta.X,
                        startPos.Y.Scale,
                        startPos.Y.Offset + delta.Y
                    )
                end
            end
        end
    end)
    
    menuBtn.InputEnded:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            dragStart = nil
        end
    end)
    
    closeBtn.MouseButton1Click:Connect(function()
        menuOpen = false
        mainFrame.Visible = false
    end)
    
    UserInputService.InputBegan:Connect(function(input, gameProcessed)
        if gameProcessed then return end
        if input.KeyCode == Enum.KeyCode.RightShift then
            menuOpen = not menuOpen
            mainFrame.Visible = menuOpen
        end
    end)
end

CreateMenu()
print("🔫 MM2 Aim Assist loaded! Нажмите 🔫 для меню.")
