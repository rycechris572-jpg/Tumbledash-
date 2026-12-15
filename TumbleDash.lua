-- Check for table that is shared between executions.
if not shared then
	return warn("No shared, no script.")
end

-- Module table.
local TumbleDash = {}

-- A second execution replaces the first.
if shared.TumbleDash then
	shared.TumbleDash.detach()
end

-- Constants.
local PUNCH_NAME = "punch" -- Text or name of the on-screen punch button, case ignored.
local MIN_RANGE = 3
local MAX_RANGE = 15
local MIN_REST = 0.1
local MAX_REST = 1.5

-- Services.
local playersService = game:GetService("Players")
local runService = game:GetService("RunService")
local userInputService = game:GetService("UserInputService")

-- State.
local localPlayer = playersService.LocalPlayer
local settings = { enabled = false, range = 7, rest = 0.45 }
local connections = {}
local lastPunch = 0
local punchButton = nil
local missingWarnedAt = -10
local gui = nil

---Root part of a living character.
---@param character Model?
---@return BasePart?
local function livingRoot(character)
	if not character then
		return nil
	end

	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local root = character:FindFirstChild("HumanoidRootPart")
	if humanoid and root and humanoid.Health > 0 then
		return root
	end

	return nil
end

---Closest living player's distance to us, in studs.
---@param myRoot BasePart
---@return number?
local function nearestDistance(myRoot)
	local best = nil

	for _, player in ipairs(playersService:GetPlayers()) do
		if player ~= localPlayer then
			local root = livingRoot(player.Character)
			if root then
				local distance = (root.Position - myRoot.Position).Magnitude
				if not best or distance < best then
					best = distance
				end
			end
		end
	end

	return best
end

---The on-screen punch button, found by its name or text and cached.
---@return GuiButton?
local function findPunchButton()
	if punchButton and punchButton:IsDescendantOf(game) then
		return punchButton
	end

	punchButton = nil

	local playerGui = localPlayer:FindFirstChildOfClass("PlayerGui")
	if not playerGui then
		return nil
	end

	for _, object in ipairs(playerGui:GetDescendants()) do
		if object:IsA("GuiButton") and object:IsDescendantOf(playerGui) and object ~= gui and not object:IsDescendantOf(gui) then
			local label = object:IsA("TextButton") and object.Text or ""
			if string.find(string.lower(object.Name), PUNCH_NAME, 1, true) or string.find(string.lower(label), PUNCH_NAME, 1, true) then
				punchButton = object
				return object
			end
		end
	end

	return nil
end

---Press the punch button the way a tap would: fire what is connected to it.
---@return boolean
local function punch()
	local button = findPunchButton()
	if not button then
		return false
	end

	for _, signal in ipairs({ button.Activated, button.MouseButton1Down, button.MouseButton1Click, button.MouseButton1Up, button.TouchTap }) do
		for _, connection in ipairs(getconnections(signal)) do
			pcall(connection.Fire, connection)
		end
	end

	return true
end

---Punch when a player is inside the range, no faster than the rest allows.
local function onHeartbeat()
	if not settings.enabled then
		return
	end

	local now = os.clock()
	if now - lastPunch < settings.rest then
		return
	end

	if userInputService:GetFocusedTextBox() then
		return
	end

	local myRoot = livingRoot(localPlayer.Character)
	if not myRoot then
		return
	end

	local distance = nearestDistance(myRoot)
	if distance and distance <= settings.range then
		lastPunch = now
		if not punch() and now - missingWarnedAt > 5 then
			missingWarnedAt = now
			warn("TumbleDash: no button named or reading '" .. PUNCH_NAME .. "' found in PlayerGui.")
		end
	end
end

---Build a small rounded frame.
---@param parent Instance
---@param size UDim2
---@param position UDim2
---@param color Color3
---@return Frame
local function box(parent, size, position, color)
	local frame = Instance.new("Frame")
	frame.Size = size
	frame.Position = position
	frame.BackgroundColor3 = color
	frame.BorderSizePixel = 0
	frame.Parent = parent

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 6)
	corner.Parent = frame

	return frame
end

---Build a text label.
---@param parent Instance
---@param text string
---@param position UDim2
---@param size UDim2
---@return TextLabel
local function text(parent, text, position, size)
	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.Position = position
	label.Size = size
	label.Text = text
	label.TextColor3 = Color3.fromRGB(235, 235, 245)
	label.Font = Enum.Font.GothamMedium
	label.TextSize = 13
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.Parent = parent

	return label
end

---A slider row that writes into settings[key].
---@param parent Instance
---@param title string
---@param y number
---@param key string
---@param min number
---@param max number
---@param format string
local function slider(parent, title, y, key, min, max, format)
	local label = text(parent, "", UDim2.fromOffset(12, y), UDim2.new(1, -24, 0, 16))
	local track = box(parent, UDim2.new(1, -24, 0, 6), UDim2.fromOffset(12, y + 22), Color3.fromRGB(48, 48, 66))
	local fill = box(track, UDim2.fromScale(0, 1), UDim2.fromOffset(0, 0), Color3.fromRGB(140, 110, 255))

	local function redraw()
		local alpha = (settings[key] - min) / (max - min)
		fill.Size = UDim2.fromScale(alpha, 1)
		label.Text = title .. "  " .. string.format(format, settings[key])
	end

	local function setFrom(x)
		local alpha = math.clamp((x - track.AbsolutePosition.X) / track.AbsoluteSize.X, 0, 1)
		settings[key] = math.floor((min + (max - min) * alpha) * 100 + 0.5) / 100
		redraw()
	end

	local dragging = false
	track.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			dragging = true
			setFrom(input.Position.X)
		end
	end)

	table.insert(connections, userInputService.InputChanged:Connect(function(input)
		if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
			setFrom(input.Position.X)
		end
	end))

	table.insert(connections, userInputService.InputEnded:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			dragging = false
		end
	end))

	redraw()
end

---Build the menu: a toggle and two sliders, draggable by its title.
local function buildMenu()
	gui = Instance.new("ScreenGui")
	gui.Name = "TumbleDash"
	gui.ResetOnSpawn = false
	gui.Parent = gethui and gethui() or game:GetService("CoreGui")

	local window = box(gui, UDim2.fromOffset(240, 168), UDim2.fromOffset(40, 120), Color3.fromRGB(20, 20, 30))
	local bar = text(window, "Tumble Dash", UDim2.fromOffset(12, 8), UDim2.new(1, -24, 0, 20))
	bar.Font = Enum.Font.GothamBold
	bar.TextSize = 15

	local toggle = box(window, UDim2.new(1, -24, 0, 30), UDim2.fromOffset(12, 36), Color3.fromRGB(48, 48, 66))
	local toggleLabel = text(toggle, "", UDim2.fromOffset(10, 0), UDim2.new(1, -20, 1, 0))

	local button = Instance.new("TextButton")
	button.BackgroundTransparency = 1
	button.Size = UDim2.fromScale(1, 1)
	button.Text = ""
	button.Parent = toggle

	local function redraw()
		toggleLabel.Text = "Auto Punch  " .. (settings.enabled and "ON" or "OFF")
		toggle.BackgroundColor3 = settings.enabled and Color3.fromRGB(110, 86, 220) or Color3.fromRGB(48, 48, 66)
	end

	button.MouseButton1Click:Connect(function()
		settings.enabled = not settings.enabled
		redraw()
	end)

	slider(window, "Range", 78, "range", MIN_RANGE, MAX_RANGE, "%.1f studs")
	slider(window, "Rest", 122, "rest", MIN_REST, MAX_REST, "%.2f s")
	redraw()

	-- Drag by the title bar.
	local dragStart, startPosition = nil, nil
	bar.Active = true
	bar.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			dragStart, startPosition = input.Position, window.Position
		end
	end)

	table.insert(connections, userInputService.InputChanged:Connect(function(input)
		if dragStart and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
			local delta = input.Position - dragStart
			window.Position = UDim2.new(startPosition.X.Scale, startPosition.X.Offset + delta.X, startPosition.Y.Scale, startPosition.Y.Offset + delta.Y)
		end
	end))

	table.insert(connections, userInputService.InputEnded:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			dragStart = nil
		end
	end))
end

---Stop everything and remove the menu.
function TumbleDash.detach()
	settings.enabled = false

	for _, connection in ipairs(connections) do
		connection:Disconnect()
	end

	table.clear(connections)

	if gui then
		gui:Destroy()
		gui = nil
	end

	if shared.TumbleDash == TumbleDash then
		shared.TumbleDash = nil
	end
end

---Start the script.
local function initializeScript()
	buildMenu()
	table.insert(connections, runService.Heartbeat:Connect(onHeartbeat))
	shared.TumbleDash = TumbleDash
end

---@param error string
local function onInitializeError(error)
	warn("Failed to initialize.")
	warn(error)
	warn(debug.traceback())
	TumbleDash.detach()
end

xpcall(initializeScript, onInitializeError)
