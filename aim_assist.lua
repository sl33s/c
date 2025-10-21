--[[ 
  aim_assist.lua
  Strong Aim-Assist + ESP (Client-side LocalScript)
  Usage: Place as LocalScript in StarterPlayer > StarterPlayerScripts
  License: MIT (feel free to change)
  IMPORTANT: Use only in your own game / test environment.
]]

-- Services
local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local StarterGui = game:GetService("StarterGui")

local localPlayer = Players.LocalPlayer
local camera = workspace.CurrentCamera

-- ================= CONFIG =================
local CONFIG = {
    -- General
    ENABLED_BY_DEFAULT = true,
    TOGGLE_KEY = Enum.KeyCode.K,              -- زر تبديل
    AIM_HOLD_BUTTON = Enum.UserInputType.MouseButton2, -- زر التفعيل (الزر اليمين)
    -- Aim properties
    AIM_STRENGTH = 0.85,   -- 0..1  (1 = أقوى تأثير)
    AIM_SMOOTH = 0.18,     -- 0..1  (قيمة تنعيم الحركة)
    AIM_FOV = 60,          -- درجات مجال الرؤية الفعال
    MAX_TARGET_DISTANCE = 250,
    PREDICTION_FACTOR = 0.22, -- لتنبؤ حركة الهدف (lead)
    -- ESP
    ESP_ENABLED = true,
    ESP_FILL_COLOR = Color3.fromRGB(255, 100, 100),
    ESP_OUTLINE_COLOR = Color3.fromRGB(255, 255, 255),
    -- Safety / restrictions
    TEAM_SAFE = true,      -- لو True ما راح يستهدف نفس الفريق
    REQUIRE_TOOL = false,  -- لو True يشتغل بس إذا اللاعب حامل Tool
    ALLOWED_TOOL_NAMES = nil, -- جدول بالأسماء لو تبي تقتصر على أسلحة معينة
}
-- ==========================================

-- State
local aimEnabled = CONFIG.ENABLED_BY_DEFAULT
local rightHeld = false
local highlights = {} -- player -> Highlight

-- Utility: team check
local Teams = game:GetService("Teams")
local function isEnemy(player)
    if not player or not player.Character then return false end
    if player == localPlayer then return false end
    if CONFIG.TEAM_SAFE then
        -- If either has no team, treat as enemy (adjust as needed)
        if not player.Team or not localPlayer.Team then
            return true
        end
        return player.Team ~= localPlayer.Team
    end
    return true
end

-- Utility: tool check
local function isHoldingAllowedTool()
    if not CONFIG.REQUIRE_TOOL then return true end
    local char = localPlayer.Character
    if not char then return false end
    local tool = char:FindFirstChildOfClass("Tool")
    if not tool then return false end
    if CONFIG.ALLOWED_TOOL_NAMES == nil then return true end
    for _, name in ipairs(CONFIG.ALLOWED_TOOL_NAMES) do
        if tool.Name == name then return true end
    end
    return false
end

-- ========== ESP (Highlight) ==========
local function ensureHighlightForPlayer(player)
    if highlights[player] and highlights[player].Parent then return end
    local h = Instance.new("Highlight")
    h.FillColor = CONFIG.ESP_FILL_COLOR
    h.OutlineColor = CONFIG.ESP_OUTLINE_COLOR
    h.Adornee = nil
    h.Parent = workspace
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
    if not CONFIG.ESP_ENABLED then
        -- disable all
        for p, _ in pairs(highlights) do
            removeHighlight(p)
        end
        return
    end

    for _, player in pairs(Players:GetPlayers()) do
        if isEnemy(player) and player.Character and (player.Character:FindFirstChild("HumanoidRootPart") or player.Character:FindFirstChild("Head")) then
            ensureHighlightForPlayer(player)
            highlights[player].Adornee = player.Character
            highlights[player].Enabled = true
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

-- initial ESP setup
spawn(function()
    wait(0.5)
    updateESP()
end)

-- ========== AIM ASSIST ==========

-- Get candidate targets (with simple prediction & visibility check)
local function getCandidates()
    local results = {}
    local camCFrame = camera.CFrame
    local camPos = camCFrame.Position
    local forward = camCFrame.LookVector

    for _, player in pairs(Players:GetPlayers()) do
        if isEnemy(player) and player.Character and player.Character.PrimaryPart then
            local root = player.Character.PrimaryPart
            local dist = (root.Position - camPos).Magnitude
            if dist <= CONFIG.MAX_TARGET_DISTANCE then
                local aimPart = player.Character:FindFirstChild("Head") or player.Character.PrimaryPart
                if aimPart then
                    local vel = Vector3.new(0,0,0)
                    if aimPart:IsA("BasePart") then
                        vel = aimPart.Velocity
                    else
                        local hrp = player.Character:FindFirstChild("HumanoidRootPart")
                        if hrp then vel = hrp.Velocity end
                    end
                    local predictedPos = aimPart.Position + vel * CONFIG.PREDICTION_FACTOR
                    local dir = (predictedPos - camPos)
                    if dir.Magnitude > 0 then
                        local dirUnit = dir.Unit
                        local dot = math.clamp(forward:Dot(dirUnit), -1, 1)
                        local angle = math.deg(math.acos(dot))

                        -- Raycast to check blocking (ignore local character)
                        local rayParams = RaycastParams.new()
                        rayParams.FilterDescendantsInstances = {localPlayer.Character}
                        rayParams.FilterType = Enum.RaycastFilterType.Blacklist
                        local r = workspace:Raycast(camPos, (predictedPos - camPos), rayParams)
                        local blocked = false
                        if r and r.Instance then
                            if not r.Instance:IsDescendantOf(player.Character) then
                                blocked = true
                            end
                        end

                        if not blocked and angle <= (CONFIG.AIM_FOV/2) then
                            table.insert(results, {
                                player = player,
                                part = aimPart,
                                predictedPos = predictedPos,
                                angle = angle,
                                distance = dist,
                            })
                        end
                    end
                end
            end
        end
    end

    return results
end

local function chooseBestTarget(candidates)
    if #candidates == 0 then return nil end
    table.sort(candidates, function(a,b)
        if a.angle == b.angle then
            return a.distance < b.distance
        end
        return a.angle < b.angle
    end)
    return candidates[1]
end

-- Input handlers
UserInputService.InputBegan:Connect(function(input, processed)
    if processed then return end
    if input.UserInputType == CONFIG.AIM_HOLD_BUTTON then
        rightHeld = true
    elseif input.KeyCode == CONFIG.TOGGLE_KEY then
        aimEnabled = not aimEnabled
        -- optional small notification
        StarterGui:SetCore("SendNotification", {
            Title = "Aim Assist",
            Text = aimEnabled and "Enabled" or "Disabled",
            Duration = 1.5
        })
    end
end)
UserInputService.InputEnded:Connect(function(input)
    if input.UserInputType == CONFIG.AIM_HOLD_BUTTON then
        rightHeld = false
    end
end)

-- Main loop: apply aim assist when enabled + right mouse held + tool check
RunService.RenderStepped:Connect(function(dt)
    -- update ESP frequently
    updateESP()

    if not aimEnabled or not rightHeld then return end
    if not isHoldingAllowedTool() then return end

    local candidates = getCandidates()
    local best = chooseBestTarget(candidates)
    if not best then return end

    -- compute desired camera looking at predictedPos
    local camPos = camera.CFrame.Position
    local desired = CFrame.new(camPos, best.predictedPos)

    -- compute smoothing factor framerate independent
    local finalStrength = math.clamp(CONFIG.AIM_STRENGTH, 0, 1)
    local smooth = math.clamp(CONFIG.AIM_SMOOTH, 0, 1)
    local smoothFactor = 1 - math.exp(-smooth * (dt * 60))
    local lerpAmount = smoothFactor * finalStrength

    camera.CFrame = camera.CFrame:Lerp(desired, lerpAmount)
end)

-- Cleanup on character respawn (optional)
local function onCharacterAdded(char)
    -- small delay then update ESP
    wait(0.2)
    updateESP()
end

localPlayer.CharacterAdded:Connect(onCharacterAdded)

print("Aim Assist + ESP loaded (client-side). Use only in your own game.")
