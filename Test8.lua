-- San Diego Auto Farm (исправлено: стабильный полёт, покупка 5 колец, продажа, отмыв)
-- Компактная версия с UI и защитой от проваливания под землю

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")
local LocalPlayer = Players.LocalPlayer

local farming = false
local flySpeed = 100          -- скорость полёта (studs/сек), как просили "до 100 единиц"
local heightAboveGround = 5   -- высота над дорогой (метров)

-- ===== НАСТРОЙКИ =====
-- Имена RemoteEvent'ов (замените на реальные, если они отличаются)
local remoteNames = {
    buy = "BuyRing",          -- покупка колец
    sell = "SellRing",        -- продажа скупщику
    launder = "LaunderMoney"  -- отмыв денег
}

-- Ручные координаты (заполните, если авто-поиск не найдёт точки)
local manualPositions = {
    shop = Vector3.new(0, 0, 0),    -- магазин колец
    buyer = Vector3.new(0, 0, 0),   -- скупщик контрабанды
    laundry = Vector3.new(0, 0, 0)  -- точка отмыва (рядом с магазином)
}

-- Имена объектов для авто-поиска (можно дополнить)
local locationNames = {
    shop = {"Ring Shop", "RingStore", "Jewelry Store", "Магазин колец"},
    buyer = {"Скупщик контрабанды", "Ring Buyer", "Buyer"},
    laundry = {"Money Laundry", "Laundry", "Отмыв денег"}
}
-- =====================

-- Кэш позиций
local cachedPositions = nil

-- Поиск позиции объекта по списку имён
local function findPosition(names)
    for _, obj in ipairs(Workspace:GetDescendants()) do
        for _, name in ipairs(names) do
            if string.lower(obj.Name) == string.lower(name) then
                if obj:IsA("BasePart") then
                    return obj.Position
                elseif obj:IsA("Model") then
                    local primary = obj:FindFirstChild("HumanoidRootPart") or obj:FindFirstChild("Torso") or obj:FindFirstChild("Head")
                    if primary then
                        return primary.Position
                    else
                        return obj:GetPivot().Position
                    end
                end
            end
        end
    end
    return nil
end

-- Получение координат всех точек (с кэшем)
local function getRoutePositions()
    if cachedPositions then
        return cachedPositions.shop, cachedPositions.buyer, cachedPositions.laundry
    end
    local shop = findPosition(locationNames.shop) or manualPositions.shop
    local buyer = findPosition(locationNames.buyer) or manualPositions.buyer
    local laundry = findPosition(locationNames.laundry) or manualPositions.laundry
    if shop == Vector3.new(0,0,0) or buyer == Vector3.new(0,0,0) or laundry == Vector3.new(0,0,0) then
        warn("[AutoFarm] Не все точки найдены. Заполните manualPositions вручную.")
    end
    cachedPositions = {shop = shop, buyer = buyer, laundry = laundry}
    return shop, buyer, laundry
end

-- Raycast для определения высоты земли
local function getGroundY(x, z)
    local rayOrigin = Vector3.new(x, 500, z)
    local rayDirection = Vector3.new(0, -1000, 0)
    local raycastParams = RaycastParams.new()
    raycastParams.FilterType = Enum.RaycastFilterType.Blacklist
    raycastParams.FilterDescendantsInstances = {LocalPlayer.Character}
    local result = Workspace:Raycast(rayOrigin, rayDirection, raycastParams)
    if result then
        return result.Position.Y
    else
        return 100  -- если земля не найдена, используем высоту 100
    end
end

-- Плавный полёт к точке с постоянной скоростью и фиксацией высоты
local function flyTo(targetPos)
    local char = LocalPlayer.Character
    if not char then return false end
    local hrp = char:FindFirstChild("HumanoidRootPart")
    if not hrp then return false end

    local startPos = hrp.Position
    local targetY = getGroundY(targetPos.X, targetPos.Z) + heightAboveGround
    local target = Vector3.new(targetPos.X, targetY, targetPos.Z)
    local distance = (target - startPos).Magnitude
    if distance < 1 then return true end

    local direction = (target - startPos).Unit
    local totalTime = distance / flySpeed
    local elapsed = 0
    local lastGroundCheck = 0

    while elapsed < totalTime and farming do
        local dt = RunService.Heartbeat:Wait()
        elapsed += dt
        local alpha = math.min(elapsed / totalTime, 1)
        local newPos = startPos:Lerp(target, alpha)

        -- Корректируем высоту не чаще раза в 0.2 сек (меньше нагрузки)
        lastGroundCheck += dt
        if lastGroundCheck >= 0.2 then
            local groundY = getGroundY(newPos.X, newPos.Z)
            newPos = Vector3.new(newPos.X, groundY + heightAboveGround, newPos.Z)
            lastGroundCheck = 0
        end

        hrp.CFrame = CFrame.new(newPos)
    end
    return true
end

-- Взаимодействие с объектом: ProximityPrompt или RemoteEvent
local function interactWithNamed(names, remoteName)
    for _, obj in ipairs(Workspace:GetDescendants()) do
        for _, name in ipairs(names) do
            if string.lower(obj.Name) == string.lower(name) then
                -- Пробуем ProximityPrompt
                local prompt = obj:FindFirstChildOfClass("ProximityPrompt") or obj:FindFirstChild("ProximityPrompt", true)
                if prompt then
                    prompt:InputHoldBegin()
                    task.wait(0.4)
                    prompt:InputHoldEnd()
                    return true
                end
                -- Пробуем RemoteEvent
                if remoteName then
                    local remote = obj:FindFirstChild(remoteName) or Workspace:FindFirstChild(remoteName)
                    if remote then
                        remote:FireServer()
                        return true
                    end
                end
            end
        end
    end
    return false
end

-- Ожидание возрождения персонажа
local function waitForCharacter()
    while farming and not (LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")) do
        task.wait(0.5)
    end
end

-- Основной цикл фарма
local function farmLoop()
    while farming do
        waitForCharacter()
        if not farming then break end

        local success, err = pcall(function()
            local shopPos, buyerPos, laundryPos = getRoutePositions()

            -- Если точки не заданы, ждём и пробуем снова
            if shopPos == Vector3.new(0,0,0) or buyerPos == Vector3.new(0,0,0) then
                warn("[AutoFarm] Маршрут не настроен. Ожидание 2 сек.")
                task.wait(2)
                return
            end

            -- 1. Летим к магазину и покупаем 5 колец
            flyTo(shopPos)
            task.wait(0.3)
            -- Отправляем RemoteEvent с аргументом 5 (покупка 5 колец)
            local buyRemote = Workspace:FindFirstChild(remoteNames.buy) or game:GetService("ReplicatedStorage"):FindFirstChild(remoteNames.buy)
            if buyRemote then
                buyRemote:FireServer(5)
            else
                -- Если RemoteEvent не найден, пробуем ProximityPrompt
                interactWithNamed(locationNames.shop, nil)
            end
            task.wait(0.5)

            -- 2. Летим к скупщику и продаём кольца
            flyTo(buyerPos)
            task.wait(0.3)
            local sellRemote = Workspace:FindFirstChild(remoteNames.sell) or game:GetService("ReplicatedStorage"):FindFirstChild(remoteNames.sell)
            if sellRemote then
                sellRemote:FireServer()
            else
                interactWithNamed(locationNames.buyer, nil)
            end
            task.wait(0.5)

            -- 3. Летим к точке отмыва (если задана) и отмываем деньги
            if laundryPos ~= Vector3.new(0,0,0) then
                flyTo(laundryPos)
                task.wait(0.3)
                local launderRemote = Workspace:FindFirstChild(remoteNames.launder) or game:GetService("ReplicatedStorage"):FindFirstChild(remoteNames.launder)
                if launderRemote then
                    launderRemote:FireServer()
                else
                    interactWithNamed(locationNames.laundry, nil)
                end
                task.wait(0.5)
            end
        end)

        if not success then
            warn("[AutoFarm] Ошибка в цикле:", err)
            task.wait(2)
        end
        task.wait(0.5)
    end
end

-- ===== UI (компактное окно) =====
local screenGui = Instance.new("ScreenGui")
screenGui.Name = "SanDiegoFarmUI"
screenGui.ResetOnSpawn = false
screenGui.Parent = LocalPlayer:WaitForChild("PlayerGui")

local mainFrame = Instance.new("Frame")
mainFrame.Size = UDim2.new(0, 180, 0, 80)
mainFrame.Position = UDim2.new(0, 20, 0, 20)
mainFrame.BackgroundColor3 = Color3.fromRGB(30, 30, 35)
mainFrame.BorderSizePixel = 0
mainFrame.ClipsDescendants = true
mainFrame.Parent = screenGui

local titleBar = Instance.new("TextButton")
titleBar.Size = UDim2.new(1, 0, 0, 22)
titleBar.BackgroundColor3 = Color3.fromRGB(45, 45, 50)
titleBar.BorderSizePixel = 0
titleBar.Text = "San Diego Farm"
titleBar.TextColor3 = Color3.fromRGB(255, 255, 255)
titleBar.Font = Enum.Font.GothamBold
titleBar.TextSize = 12
titleBar.Parent = mainFrame

local toggleBtn = Instance.new("TextButton")
toggleBtn.Size = UDim2.new(1, -20, 0, 32)
toggleBtn.Position = UDim2.new(0, 10, 0, 32)
toggleBtn.BackgroundColor3 = Color3.fromRGB(200, 50, 50)
toggleBtn.BorderSizePixel = 0
toggleBtn.Text = "Авто-фарм: ВЫКЛ"
toggleBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
toggleBtn.Font = Enum.Font.GothamBold
toggleBtn.TextSize = 12
toggleBtn.Parent = mainFrame

local collapsed = false
titleBar.Activated:Connect(function()
    collapsed = not collapsed
    mainFrame.Size = collapsed and UDim2.new(0, 180, 0, 22) or UDim2.new(0, 180, 0, 80)
    toggleBtn.Visible = not collapsed
end)

local farmThread = nil
toggleBtn.Activated:Connect(function()
    farming = not farming
    if farming then
        toggleBtn.Text = "Авто-фарм: ВКЛ"
        toggleBtn.BackgroundColor3 = Color3.fromRGB(50, 200, 50)
        cachedPositions = nil  -- сброс кэша, чтобы переискать точки
        farmThread = task.spawn(farmLoop)
    else
        toggleBtn.Text = "Авто-фарм: ВЫКЛ"
        toggleBtn.BackgroundColor3 = Color3.fromRGB(200, 50, 50)
        if farmThread then
            task.cancel(farmThread)
            farmThread = nil
        end
    end
end)

print("San Diego AutoFarm загружен.")
