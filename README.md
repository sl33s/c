-- LocalScript (StarterPlayerScripts)
local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")

local localPlayer = Players.LocalPlayer
local camera = workspace.CurrentCamera

-- CONFIG
local ESP_ENABLED = true
local AIM_ASSIST_ENABLED = true
local AIM_FOV = 60            -- درجة الحقل التي يسمح بالتصويب نحو الهدف (درجات)
local AIM_SMOOTH = 0.12      -- قيمة الlerp لتنعيم التصويب (0-1)؛ أصغر = أبطأ
local RIGHT_MOUSE_BUTTON = Enum.UserInputType.MouseButton2

-- Helpers
local function isEnemy(player)
    if player == localPlayer then return false end
    -- إذا عندك نظام فرق/تيم، ضع المنطق هنا
    return true
end

-- Create/cleanup highlight for each character
local highlights = {} -- player -> Highlight instance

local function ensureHighlightForPlayer(player)
    if highlights[player] and highlights[player].Parent then return end
    local h = Instance.new("Highlight")
    h.FillColor = Color3.fromRGB(255, 100, 100)
    h.OutlineColor = Color3.fromRGB(255, 255, 255)
    h.Adornee = nil
    h.Parent = workspace -- أو player.Character
    highlights[player] = h
end

local function removeHighlight(player)
    local h = highlights[player]
    if h then
        h:Destroy()
        highlights[player] = nil
    end
end

local function updateESP()
    for _, player in pairs(Players:GetPlayers()) do
        if isEnemy(player) and player.Character and player.Character:FindFirstChild("HumanoidRootPart") then
            ensureHighlightForPlayer(player)
            highlights[player].Adornee = player.Character
            highlights[player].Enabled = ESP_ENABLED
        else
            removeHighlight(player)
        end
    end
end

Players.PlayerAdded:Connect(function(p)
    p.CharacterAdded:Connect(function()
        updateESP()
    end)
end)

Players.PlayerRemoving:Connect(function(p)
    removeHighlight(p)
end)

-- Initial update
updateESP()

-- Aim assist logic: find closest visible target within FOV
local function getTargetInFOV()
    local bestPlayer = nil
    local bestAngle = AIM_FOV/2
    local camCFrame = camera.CFrame
    local camPos = camCFrame.Position
    for _, player in pairs(Players:GetPlayers()) do
        if isEnemy(player) and player.Character and player.Character:FindFirstChild("Head") then
            local head = player.Character.Head
            local dir = (head.Position - camPos).Unit
            local forward = camCFrame.LookVector
            local angle = math.deg(math.acos(math.clamp(forward:Dot(dir), -1, 1)))
            if angle <= AIM_FOV/2 then
                -- Optional: Raycast to check visibility
                local rayParams = RaycastParams.new()
                rayParams.FilterDescendantsInstances = {localPlayer.Character}
                rayParams.FilterType = Enum.RaycastFilterType.Blacklist
                local r = workspace:Raycast(camPos, head.Position - camPos, rayParams)
                local blocked = r and r.Instance and not r.Instance:IsDescendantOf(player.Character)
                if not blocked then
                    if angle < bestAngle then
                        bestAngle = angle
                        bestPlayer = player
                    end
                end
            end
        end
    end
    return bestPlayer
end

-- State for right mouse held
local rightHeld = false
UserInputService.InputBegan:Connect(function(input, processed)
    if processed then return end
    if input.UserInputType == RIGHT_MOUSE_BUTTON then
        rightHeld = true
    end
end)
UserInputService.InputEnded:Connect(function(input)
    if input.UserInputType == RIGHT_MOUSE_BUTTON then
        rightHeld = false
    end
end)

-- Main loop: update ESP and apply aim assist when right mouse down
RunService.RenderStepped:Connect(function(delta)
    updateESP()

    if AIM_ASSIST_ENABLED and rightHeld then
        local targetPlayer = getTargetInFOV()
        if targetPlayer and targetPlayer.Character and targetPlayer.Character:FindFirstChild("Head") then
            local headPos = targetPlayer.Character.Head.Position
            -- Compute desired camera CFrame looking at head (keep camera distance)
            local camPos = camera.CFrame.Position
            local desiredLook = CFrame.new(camPos, headPos)
            -- Smoothly interpolate camera CFrame
            local newCFrame = camera.CFrame:Lerp(desiredLook, math.clamp(AIM_SMOOTH, 0, 1))
            camera.CFrame = newCFrame
        end
    end
end)
