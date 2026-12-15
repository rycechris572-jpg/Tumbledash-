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
local MATERIALS = { "Plastic", "SmoothPlastic", "Neon", "Glass", "ForceField", "Metal", "Foil", "Ice", "Marble", "Granite" }
local TEXTURE_NAME = "TumbleDashTexture"

-- Services.
local playersService = game:GetService("Players")
local runService = game:GetService("RunService")
local userInputService = game:GetService("UserInputService")

-- State.
local localPlayer = playersService.LocalPlayer
local settings = {
	enabled = false,
	range = 7,
	rest = 0.45,
	look = false,
	hue = 0.62,
	saturation = 0.8,
	brightness = 1,
	transparency = 0,
	material = 1,
	rainbow = false,
	accessories = false,
	texture = "",
}
local originals = setmetatable({}, { __mode = "k" })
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

---Parts of our character the look applies to.
---@return BasePart[]
local function lookParts()
	local parts = {}
	local character = localPlayer.Character
	if not character then
		return parts
	end

	for _, object in ipairs(character:GetDescendants()) do
		if object:IsA("BasePart") and object.Name ~= "HumanoidRootPart" then
			local accessory = object:FindFirstAncestorWhichIsA("Accessory")
			if settings.accessories or not accessory then
				table.insert(parts, object)
			end
		end
	end

	return parts
end

---Put a part back the way it was, texture included.
---@param part BasePart
local function restorePart(part)
	local original = originals[part]
	if original then
		part.Color, part.Material, part.Transparency = original.color, original.material, original.transparency
		originals[part] = nil
	end

	for _, child in ipairs(part:GetChildren()) do
		if child.Name == TEXTURE_NAME then
			child:Destroy()
		end
	end
end

---The color the look has right now.
---@return Color3
local function lookColor()
	local hue = settings.rainbow and (os.clock() * 0.25) % 1 or settings.hue
	return Color3.fromHSV(hue, settings.saturation, settings.brightness)
end

---Apply the look to our character. Only our own client sees any of it.
local function applyLook()
	for _, part in ipairs(lookParts()) do
		if settings.look then
			originals[part] = originals[part] or { color = part.Color, material = part.Material, transparency = part.Transparency }
			part.Color = lookColor()
			part.Material = Enum.Material[MATERIALS[settings.material]]
			part.Transparency = settings.transparency

			local id = string.gsub(settings.texture, "%D", "")
			local existing = part:FindFirstChild(TEXTURE_NAME)
			if id == "" then
				if existing then
					for _, child in ipairs(part:GetChildren()) do
						if child.Name == TEXTURE_NAME then
							child:Destroy()
						end
					end
				end
			elseif not existing or existing.Texture ~= "rbxassetid://" .. id then
				for _, child in ipairs(part:GetChildren()) do
					if child.Name == TEXTURE_NAME then
						child:Destroy()
					end
				end

				for _, face in ipairs(Enum.NormalId:GetEnumItems()) do
					local texture = Instance.new("Texture")
					texture.Name = TEXTURE_NAME
					texture.Texture = "rbxassetid://" .. id
					texture.Face = face
					texture.StudsPerTileU = 2
					texture.StudsPerTileV = 2
					texture.Parent = part
				end
			end
		else
			restorePart(part)
		end
	end

	-- Parts that left the look (accessories switched off) go back too.
	if not settings.accessories then
		local character = localPlayer.Character
		for part in pairs(originals) do
			if part.Parent and character and part:FindFirstAncestorWhichIsA("Accessory") then
				restorePart(part)
			end
		end
	end
end

---Keep the look on through respawns and newly added accessories.
---@param character Model
local function watchCharacter(character)
	table.clear(originals)
	task.wait(0.5)
	applyLook()

	table.insert(connections, character.DescendantAdded:Connect(function(object)
		if settings.look and object:IsA("BasePart") then
			task.defer(applyLook)
		end
	end))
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
---@param onChange function?
local function slider(parent, title, y, key, min, max, format, onChange)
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
		if onChange then
			onChange()
		end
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

---A toggle row that flips settings[key].
---@param parent Instance
---@param title string
---@param y number
---@param key string
---@param onChange function?
local function toggle(parent, title, y, key, onChange)
	local row = box(parent, UDim2.new(1, -24, 0, 30), UDim2.fromOffset(12, y), Color3.fromRGB(48, 48, 66))
	local label = text(row, "", UDim2.fromOffset(10, 0), UDim2.new(1, -20, 1, 0))

	local button = Instance.new("TextButton")
	button.BackgroundTransparency = 1
	button.Size = UDim2.fromScale(1, 1)
	button.Text = ""
	button.Parent = row

	local function redraw()
		label.Text = title .. "  " .. (settings[key] and "ON" or "OFF")
		row.BackgroundColor3 = settings[key] and Color3.fromRGB(110, 86, 220) or Color3.fromRGB(48, 48, 66)
	end

	button.Activated:Connect(function()
		settings[key] = not settings[key]
		redraw()
		if onChange then
			onChange()
		end
	end)

	redraw()
end

---Build the menu: a scrolling window with Auto Punch and the character look, draggable by its title.
local function buildMenu()
	gui = Instance.new("ScreenGui")
	gui.Name = "TumbleDash"
	gui.ResetOnSpawn = false
	gui.Parent = gethui and gethui() or game:GetService("CoreGui")

	local window = box(gui, UDim2.fromOffset(240, 330), UDim2.fromOffset(40, 80), Color3.fromRGB(20, 20, 30))
	local bar = text(window, "Tumble Dash", UDim2.fromOffset(12, 8), UDim2.new(1, -24, 0, 20))
	bar.Font = Enum.Font.GothamBold
	bar.TextSize = 15

	local scroll = Instance.new("ScrollingFrame")
	scroll.BackgroundTransparency = 1
	scroll.BorderSizePixel = 0
	scroll.Position = UDim2.fromOffset(0, 34)
	scroll.Size = UDim2.new(1, 0, 1, -40)
	scroll.CanvasSize = UDim2.fromOffset(0, 660)
	scroll.ScrollBarThickness = 3
	scroll.Parent = window

	toggle(scroll, "Auto Punch", 2, "enabled")
	slider(scroll, "Range", 44, "range", MIN_RANGE, MAX_RANGE, "%.1f studs")
	slider(scroll, "Rest", 88, "rest", MIN_REST, MAX_REST, "%.2f s")

	local header = text(scroll, "Character look (only you see it)", UDim2.fromOffset(12, 134), UDim2.new(1, -24, 0, 16))
	header.Font = Enum.Font.GothamBold

	toggle(scroll, "Custom look", 156, "look", applyLook)
	slider(scroll, "Hue", 198, "hue", 0, 1, "%.2f", applyLook)
	slider(scroll, "Saturation", 242, "saturation", 0, 1, "%.2f", applyLook)
	slider(scroll, "Brightness", 286, "brightness", 0, 1, "%.2f", applyLook)
	slider(scroll, "Transparency", 330, "transparency", 0, 0.95, "%.2f", applyLook)
	toggle(scroll, "Rainbow", 374, "rainbow")
	toggle(scroll, "Accessories", 410, "accessories", applyLook)

	local materialRow = box(scroll, UDim2.new(1, -24, 0, 30), UDim2.fromOffset(12, 446), Color3.fromRGB(48, 48, 66))
	local materialLabel = text(materialRow, "", UDim2.fromOffset(10, 0), UDim2.new(1, -20, 1, 0))
	local materialButton = Instance.new("TextButton")
	materialButton.BackgroundTransparency = 1
	materialButton.Size = UDim2.fromScale(1, 1)
	materialButton.Text = ""
	materialButton.Parent = materialRow

	local function redrawMaterial()
		materialLabel.Text = "Material  " .. MATERIALS[settings.material]
	end

	materialButton.Activated:Connect(function()
		settings.material = settings.material % #MATERIALS + 1
		redrawMaterial()
		applyLook()
	end)

	redrawMaterial()

	text(scroll, "Texture id (blank for none)", UDim2.fromOffset(12, 486), UDim2.new(1, -24, 0, 16))
	local input = Instance.new("TextBox")
	input.BackgroundColor3 = Color3.fromRGB(48, 48, 66)
	input.BorderSizePixel = 0
	input.Position = UDim2.fromOffset(12, 508)
	input.Size = UDim2.new(1, -24, 0, 30)
	input.Text = ""
	input.PlaceholderText = "asset id"
	input.TextColor3 = Color3.fromRGB(235, 235, 245)
	input.PlaceholderColor3 = Color3.fromRGB(130, 130, 150)
	input.Font = Enum.Font.GothamMedium
	input.TextSize = 13
	input.ClearTextOnFocus = false
	input.Parent = scroll

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 6)
	corner.Parent = input

	input.FocusLost:Connect(function()
		settings.texture = input.Text
		applyLook()
	end)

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
	settings.look = false
	pcall(applyLook)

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

	table.insert(connections, runService.Heartbeat:Connect(function()
		if settings.look and settings.rainbow then
			local color = lookColor()
			for part in pairs(originals) do
				if part.Parent then
					part.Color = color
				end
			end
		end
	end))

	if localPlayer.Character then
		task.spawn(watchCharacter, localPlayer.Character)
	end

	table.insert(connections, localPlayer.CharacterAdded:Connect(watchCharacter))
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
