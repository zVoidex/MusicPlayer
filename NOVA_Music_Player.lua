--[==[
NOVA Music Player for Delta / compatible Roblox executors

SETUP
1. Run this script once. It creates:
      SpotifyPlayer/Music/
      SpotifyPlayer/playlist.json
2. Put your own MP3 / OGG / WAV / M4A audio files in SpotifyPlayer/Music.
3. Re-open the player and tap Add > Refresh, then tap + beside a track.
4. Tap Playlist > Play to listen. The playlist is saved between sessions.

Requirements exposed by the executor:
  makefolder, isfolder, listfiles, isfile, writefile, readfile, delfile,
  getcustomasset (or getsynasset), and gethui (optional).

The script uses local files in the executor's workspace. It does not download
or extract Spotify/YouTube streams. Audio playback depends on the executor's
local-asset support and the audio format supported by Roblox on that device.
]==]

local Players = game:GetService("Players")
local CoreGui = game:GetService("CoreGui")
local SoundService = game:GetService("SoundService")
local HttpService = game:GetService("HttpService")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")

local player = Players.LocalPlayer
if not player then
    warn("[Local Music] LocalPlayer is not available.")
    return
end

-- Executor functions are checked before use so unsupported builds fail clearly.
local fs = {
    makefolder = makefolder,
    isfolder = isfolder,
    listfiles = listfiles,
    isfile = isfile,
    writefile = writefile,
    readfile = readfile,
    delfile = delfile,
    getcustomasset = getcustomasset or getsynasset,
    gethui = gethui,
}

local required = {"makefolder", "isfolder", "listfiles", "isfile", "writefile", "readfile", "delfile", "getcustomasset"}
for _, key in ipairs(required) do
    if type(fs[key]) ~= "function" then
        warn("[Local Music] Missing executor function: " .. key)
        return
    end
end

local ROOT = "SpotifyPlayer"
local MUSIC_DIR = ROOT .. "/Music"
local PLAYLIST_FILE = ROOT .. "/playlist.json"
local GUI_NAME = "NovaMusicPlayerGui"
local SOUND_NAME = "NovaLocalMusicSound"

local function safeCall(fn, ...)
    local ok, result = pcall(fn, ...)
    if ok then
        return true, result
    end
    return false, result
end

-- Create our own storage folders; never clear or overwrite the Music folder.
if not fs.isfolder(ROOT) then
    local ok, err = safeCall(fs.makefolder, ROOT)
    if not ok then
        warn("[Local Music] Could not create " .. ROOT .. ": " .. tostring(err))
        return
    end
end
if not fs.isfolder(MUSIC_DIR) then
    local ok, err = safeCall(fs.makefolder, MUSIC_DIR)
    if not ok then
        warn("[Local Music] Could not create " .. MUSIC_DIR .. ": " .. tostring(err))
        return
    end
end

local function basename(path)
    path = tostring(path):gsub("\\", "/")
    return path:match("([^/]+)$") or path
end

local function displayName(path)
    local name = basename(path)
    name = name:gsub("%.[^%.]+$", "")
    name = name:gsub("[_%-]+", " ")
    return name
end

local function isAudioFile(path)
    local lower = tostring(path):lower()
    return lower:match("%.mp3$") ~= nil
        or lower:match("%.ogg$") ~= nil
        or lower:match("%.wav$") ~= nil
        or lower:match("%.m4a$") ~= nil
end

local function loadPlaylist()
    if not fs.isfile(PLAYLIST_FILE) then
        return {}
    end

    local ok, raw = safeCall(fs.readfile, PLAYLIST_FILE)
    if not ok or type(raw) ~= "string" or raw == "" then
        return {}
    end

    local decodeOK, data = pcall(function()
        return HttpService:JSONDecode(raw)
    end)
    if not decodeOK or type(data) ~= "table" then
        warn("[Local Music] playlist.json was unreadable; starting with an empty playlist.")
        return {}
    end

    local cleaned = {}
    for _, item in ipairs(data) do
        if type(item) == "table" and type(item.path) == "string" and isAudioFile(item.path) then
            table.insert(cleaned, {
                path = item.path,
                name = type(item.name) == "string" and item.name or displayName(item.path),
            })
        end
    end
    return cleaned
end

local playlist = loadPlaylist()

local function savePlaylist()
    local ok, encoded = pcall(function()
        return HttpService:JSONEncode(playlist)
    end)
    if not ok then
        return false, "Could not encode playlist."
    end

    local writeOK, err = safeCall(fs.writefile, PLAYLIST_FILE, encoded)
    if not writeOK then
        return false, "Could not save playlist: " .. tostring(err)
    end
    return true
end

local function scanMusicFolder()
    local ok, files = safeCall(fs.listfiles, MUSIC_DIR)
    if not ok or type(files) ~= "table" then
        return {}, "Could not read the Music folder."
    end

    local found = {}
    for _, listedPath in ipairs(files) do
        if type(listedPath) == "string" then
            local path = listedPath:gsub("\\", "/")
            local shortName = basename(path)

            -- Some executors return only a filename, others return the full workspace path.
            if not fs.isfile(path) then
                local localPath = MUSIC_DIR .. "/" .. shortName
                if fs.isfile(localPath) then
                    path = localPath
                end
            end

            if fs.isfile(path) and isAudioFile(path) then
                table.insert(found, {path = path, name = displayName(path)})
            end
        end
    end

    table.sort(found, function(a, b)
        return a.name:lower() < b.name:lower()
    end)
    return found
end

-- Reuse/remove an earlier copy if the user executes the script again.
local oldGuiParent
if type(fs.gethui) == "function" then
    local ok, result = safeCall(fs.gethui)
    if ok then oldGuiParent = result end
end
oldGuiParent = oldGuiParent or CoreGui
local oldGui = oldGuiParent:FindFirstChild(GUI_NAME)
if oldGui then oldGui:Destroy() end
local legacyGui = oldGuiParent:FindFirstChild("SpotifyLocalMusicGui")
if legacyGui then legacyGui:Destroy() end

for _, existing in ipairs(SoundService:GetChildren()) do
    if existing.Name == SOUND_NAME or existing.Name == "SpotifyLocalMusicSound" then
        existing:Stop()
        existing:Destroy()
    end
end

local gui = Instance.new("ScreenGui")
gui.Name = GUI_NAME
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.DisplayOrder = 999999
pcall(function() gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling end)

gui.Parent = oldGuiParent

local COLORS = {
    green = Color3.fromRGB(45, 220, 132),
    greenDark = Color3.fromRGB(22, 150, 105),
    black = Color3.fromRGB(9, 13, 17),
    panel = Color3.fromRGB(16, 23, 28),
    row = Color3.fromRGB(25, 35, 40),
    rowHover = Color3.fromRGB(34, 48, 53),
    white = Color3.fromRGB(241, 248, 246),
    muted = Color3.fromRGB(139, 160, 158),
    line = Color3.fromRGB(48, 68, 70),
    red = Color3.fromRGB(255, 105, 115),
    teal = Color3.fromRGB(36, 190, 168),
}

local function corner(instance, radius)
    local c = Instance.new("UICorner")
    c.CornerRadius = UDim.new(0, radius or 10)
    c.Parent = instance
    return c
end

local function stroke(instance, color, transparency, thickness)
    local s = Instance.new("UIStroke")
    s.Color = color or COLORS.line
    s.Transparency = transparency or 0
    s.Thickness = thickness or 1
    s.Parent = instance
    return s
end

local function gradient(instance, first, second, rotation)
    local g = Instance.new("UIGradient")
    g.Color = ColorSequence.new({
        ColorSequenceKeypoint.new(0, first),
        ColorSequenceKeypoint.new(1, second),
    })
    g.Rotation = rotation or 0
    g.Parent = instance
    return g
end

local function makeLabel(parent, text, size, position, textSize, color, font)
    local label = Instance.new("TextLabel")
    label.BackgroundTransparency = 1
    label.Text = text or ""
    label.Size = size
    label.Position = position
    label.Font = font or Enum.Font.Gotham
    label.TextSize = textSize or 14
    label.TextColor3 = color or COLORS.white
    label.TextXAlignment = Enum.TextXAlignment.Left
    label.TextYAlignment = Enum.TextYAlignment.Center
    label.Parent = parent
    return label
end

local function makeButton(parent, text, size, position, color, textColor)
    local button = Instance.new("TextButton")
    button.AutoButtonColor = true
    button.Text = text
    button.Size = size
    button.Position = position
    button.BackgroundColor3 = color or COLORS.row
    button.TextColor3 = textColor or COLORS.white
    button.Font = Enum.Font.GothamSemibold
    button.TextSize = 14
    button.BorderSizePixel = 0
    button.Parent = parent
    corner(button, 9)
    return button
end

-- NOVA floating launcher: a custom orbit / soundwave mark, tucked below Roblox's top bar.
local toggle = Instance.new("TextButton")
toggle.Name = "NovaMusicToggle"
toggle.Size = UDim2.fromOffset(50, 50)
toggle.Position = UDim2.new(0, 12, 0, 58)
toggle.BackgroundColor3 = COLORS.green
toggle.Text = ""
toggle.BorderSizePixel = 0
toggle.AutoButtonColor = true
toggle.Parent = gui
corner(toggle, 18)
stroke(toggle, Color3.fromRGB(120, 255, 194), 0.12, 1.6)
gradient(toggle, Color3.fromRGB(60, 235, 145), Color3.fromRGB(18, 139, 127), 45)

local toggleMark = makeLabel(toggle, "N", UDim2.fromScale(1, 1), UDim2.fromScale(0, 0), 27, Color3.fromRGB(5, 24, 20), Enum.Font.GothamBlack)
toggleMark.TextXAlignment = Enum.TextXAlignment.Center
toggleMark.ZIndex = 2
local orbit = Instance.new("Frame")
orbit.Name = "OrbitRing"
orbit.BackgroundTransparency = 1
orbit.Size = UDim2.fromOffset(35, 35)
orbit.AnchorPoint = Vector2.new(0.5, 0.5)
orbit.Position = UDim2.fromScale(0.5, 0.5)
orbit.Rotation = -28
orbit.Parent = toggle
orbit.ZIndex = 3
local orbitStroke = Instance.new("UIStroke")
orbitStroke.Color = Color3.fromRGB(7, 42, 33)
orbitStroke.Thickness = 1.4
orbitStroke.Transparency = 0.18
orbitStroke.Parent = orbit
corner(orbit, 18)

-- Soft teal drop-shadow gives the player a floating, layered feel.
local panelShadow = Instance.new("Frame")
panelShadow.Name = "NovaPanelShadow"
panelShadow.AnchorPoint = Vector2.new(0.5, 0.5)
panelShadow.Position = UDim2.new(0.5, 0, 0.5, 9)
panelShadow.Size = UDim2.fromOffset(466, 576)
panelShadow.BackgroundColor3 = Color3.fromRGB(12, 105, 78)
panelShadow.BackgroundTransparency = 0.72
panelShadow.BorderSizePixel = 0
panelShadow.Visible = false
panelShadow.Parent = gui
corner(panelShadow, 24)
local shadowScale = Instance.new("UIScale")
shadowScale.Parent = panelShadow

-- Main centered panel.
local panel = Instance.new("Frame")
panel.Name = "MusicPanel"
panel.AnchorPoint = Vector2.new(0.5, 0.5)
panel.Position = UDim2.fromScale(0.5, 0.5)
panel.Size = UDim2.fromOffset(460, 570)
panel.BackgroundColor3 = COLORS.black
panel.BorderSizePixel = 0
panel.Visible = false
panel.Parent = gui
corner(panel, 22)
stroke(panel, Color3.fromRGB(55, 105, 91), 0.12, 1.3)
gradient(panel, Color3.fromRGB(12, 19, 23), Color3.fromRGB(7, 12, 16), 90)

local scale = Instance.new("UIScale")
scale.Parent = panel
local function updateScale()
    local camera = workspace.CurrentCamera
    if camera then
        local viewport = camera.ViewportSize
        local fit = math.clamp(math.min(viewport.X / 500, viewport.Y / 620), 0.72, 1)
        scale.Scale = fit
        shadowScale.Scale = fit
    end
end
updateScale()
if workspace.CurrentCamera then
    workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(updateScale)
end

local header = Instance.new("Frame")
header.Size = UDim2.new(1, 0, 0, 86)
header.BackgroundColor3 = COLORS.panel
header.BorderSizePixel = 0
header.Parent = panel
corner(header, 22)
gradient(header, Color3.fromRGB(25, 57, 48), Color3.fromRGB(17, 28, 34), 0)

local logo = Instance.new("Frame")
logo.Size = UDim2.fromOffset(48, 48)
logo.Position = UDim2.fromOffset(18, 18)
logo.BackgroundColor3 = COLORS.green
logo.BorderSizePixel = 0
logo.Parent = header
corner(logo, 15)
gradient(logo, Color3.fromRGB(64, 239, 150), Color3.fromRGB(28, 166, 151), 45)
local logoN = makeLabel(logo, "N", UDim2.fromScale(1, 1), UDim2.fromScale(0, 0), 27, Color3.fromRGB(5, 24, 20), Enum.Font.GothamBlack)
logoN.TextXAlignment = Enum.TextXAlignment.Center

makeLabel(header, "NOVA", UDim2.new(1, -150, 0, 30), UDim2.fromOffset(79, 15), 21, COLORS.white, Enum.Font.GothamBlack)
makeLabel(header, "PERSONAL AUDIO DECK  /  LOCAL LIBRARY", UDim2.new(1, -150, 0, 18), UDim2.fromOffset(80, 46), 9, Color3.fromRGB(164, 205, 190), Enum.Font.GothamSemibold)

local closeButton = makeButton(header, "×", UDim2.fromOffset(36, 36), UDim2.new(1, -48, 0, 24), COLORS.row, COLORS.white)
closeButton.TextSize = 23
closeButton.Activated:Connect(function()
    panel.Visible = false
    panelShadow.Visible = false
end)

-- Mute only game-created Sound instances. The player's local music Sound is exempt.
local setStatus -- forward declaration for mute-button feedback
local muteButton = makeButton(header, "◖))", UDim2.fromOffset(38, 36), UDim2.new(1, -94, 0, 24), COLORS.row, COLORS.white)
muteButton.TextSize = 13
muteButton.Text = "♪"
muteButton:SetAttribute("Muted", false)
local gameMuted = false
local savedVolumes = setmetatable({}, {__mode = "k"})

local function muteOneGameSound(instance)
    if not gameMuted or not instance:IsA("Sound") or instance.Name == SOUND_NAME then return end
    if savedVolumes[instance] == nil then
        savedVolumes[instance] = instance.Volume
    end
    instance.Volume = 0
end

local function setGameMuted(enabled)
    gameMuted = enabled
    if enabled then
        for _, instance in ipairs(game:GetDescendants()) do
            muteOneGameSound(instance)
        end
        muteButton.Text = "×"
        muteButton.BackgroundColor3 = COLORS.green
        muteButton.TextColor3 = Color3.fromRGB(8, 20, 12)
        setStatus("Game sounds muted · Your music stays on")
    else
        for sound, volume in pairs(savedVolumes) do
            if sound and sound.Parent then
                pcall(function() sound.Volume = volume end)
            end
            savedVolumes[sound] = nil
        end
        muteButton.Text = "♪"
        muteButton.BackgroundColor3 = COLORS.row
        muteButton.TextColor3 = COLORS.white
        setStatus("Game sounds restored")
    end
    muteButton:SetAttribute("Muted", enabled)
end

muteButton.Activated:Connect(function()
    setGameMuted(not gameMuted)
end)
game.DescendantAdded:Connect(function(instance)
    if gameMuted then
        task.defer(muteOneGameSound, instance)
    end
end)

local tabs = Instance.new("Frame")
tabs.BackgroundTransparency = 1
tabs.Size = UDim2.new(1, -32, 0, 44)
tabs.Position = UDim2.fromOffset(16, 101)
tabs.Parent = panel

local addTab = makeButton(tabs, "＋   ADD MUSIC", UDim2.new(0.5, -5, 1, 0), UDim2.fromOffset(0, 0), COLORS.row, COLORS.white)
local playlistTab = makeButton(tabs, "▤   PLAYLIST", UDim2.new(0.5, -5, 1, 0), UDim2.new(0.5, 5, 0, 0), COLORS.green, Color3.fromRGB(8, 20, 12))

local list = Instance.new("ScrollingFrame")
list.Name = "TrackList"
list.Size = UDim2.new(1, -32, 1, -340)
list.Position = UDim2.fromOffset(16, 190)
list.BackgroundTransparency = 1
list.BorderSizePixel = 0
list.ScrollBarThickness = 4
list.ScrollBarImageColor3 = COLORS.green
list.CanvasSize = UDim2.new(0, 0, 0, 0)
list.AutomaticCanvasSize = Enum.AutomaticSize.Y
list.Parent = panel

local layout = Instance.new("UIListLayout")
layout.Padding = UDim.new(0, 8)
layout.SortOrder = Enum.SortOrder.LayoutOrder
layout.Parent = list

local footerLine = Instance.new("Frame")
footerLine.Size = UDim2.new(1, -32, 0, 1)
footerLine.Position = UDim2.new(0, 16, 1, -38)
footerLine.BackgroundColor3 = COLORS.line
footerLine.BorderSizePixel = 0
footerLine.Parent = panel

local status = makeLabel(panel, "Music folder ready: " .. MUSIC_DIR, UDim2.new(1, -34, 0, 25), UDim2.new(0, 17, 1, -32), 10, COLORS.muted)
status.TextTruncate = Enum.TextTruncate.AtEnd

local currentSound = nil
local currentPath = nil
local repeatCurrent = false

-- Compact now-playing strip with a seek slider and elapsed / total time.
local nowPlaying = Instance.new("Frame")
nowPlaying.Name = "NowPlaying"
nowPlaying.Size = UDim2.new(1, -32, 0, 88)
nowPlaying.Position = UDim2.new(0, 16, 1, -132)
nowPlaying.BackgroundColor3 = COLORS.panel
nowPlaying.BorderSizePixel = 0
nowPlaying.Parent = panel
corner(nowPlaying, 14)
stroke(nowPlaying, Color3.fromRGB(48, 91, 78), 0.35, 1)
gradient(nowPlaying, Color3.fromRGB(24, 39, 40), Color3.fromRGB(16, 25, 31), 0)

local nowTitle = makeLabel(nowPlaying, "NOTHING PLAYING", UDim2.new(1, -74, 0, 23), UDim2.fromOffset(13, 7), 12, COLORS.white, Enum.Font.GothamBold)
nowTitle.TextTruncate = Enum.TextTruncate.AtEnd
local repeatButton = makeButton(nowPlaying, "↻", UDim2.fromOffset(34, 34), UDim2.new(1, -47, 0, 5), COLORS.row, COLORS.muted)
repeatButton.Name = "RepeatCurrentTrack"
repeatButton.TextSize = 23
repeatButton.Font = Enum.Font.GothamBold
repeatButton.ClipsDescendants = true
repeatButton:FindFirstChildOfClass("UICorner").CornerRadius = UDim.new(1, 0)
stroke(repeatButton, Color3.fromRGB(77, 117, 105), 0.25, 1)
repeatButton:SetAttribute("Enabled", false)
local function updateRepeatButton()
    if repeatCurrent then
        repeatButton.BackgroundColor3 = COLORS.green
        repeatButton.TextColor3 = Color3.fromRGB(5, 24, 20)
        repeatButton:SetAttribute("Enabled", true)
    else
        repeatButton.BackgroundColor3 = COLORS.row
        repeatButton.TextColor3 = COLORS.muted
        repeatButton:SetAttribute("Enabled", false)
    end
end
updateRepeatButton()
repeatButton.Activated:Connect(function()
    repeatCurrent = not repeatCurrent
    if currentSound then
        currentSound.Looped = repeatCurrent
    end
    updateRepeatButton()
    if repeatCurrent then
        setStatus("Repeat current track enabled")
    else
        setStatus("Repeat current track disabled")
    end
end)
local progressBack = Instance.new("Frame")
progressBack.Name = "ProgressTrack"
progressBack.Size = UDim2.new(1, -24, 0, 5)
progressBack.Position = UDim2.fromOffset(13, 45)
progressBack.BackgroundColor3 = COLORS.line
progressBack.BorderSizePixel = 0
progressBack.Parent = nowPlaying
corner(progressBack, 5)
local progressFill = Instance.new("Frame")
progressFill.Size = UDim2.new(0, 0, 1, 0)
progressFill.BackgroundColor3 = COLORS.green
progressFill.BorderSizePixel = 0
progressFill.Parent = progressBack
corner(progressFill, 5)
local progressKnob = Instance.new("Frame")
progressKnob.Size = UDim2.fromOffset(11, 11)
progressKnob.AnchorPoint = Vector2.new(0.5, 0.5)
progressKnob.Position = UDim2.new(0, 0, 0.5, 0)
progressKnob.BackgroundColor3 = COLORS.white
progressKnob.BorderSizePixel = 0
progressKnob.Parent = progressBack
corner(progressKnob, 6)
local seekButton = Instance.new("TextButton")
seekButton.Name = "SeekHitbox"
seekButton.BackgroundTransparency = 1
seekButton.Text = ""
seekButton.Size = UDim2.new(1, 0, 0, 22)
seekButton.Position = UDim2.new(0, 0, 0.5, -11)
seekButton.Parent = progressBack
local elapsedLabel = makeLabel(nowPlaying, "0:00", UDim2.fromOffset(45, 17), UDim2.fromOffset(13, 57), 9, COLORS.muted)
local durationLabel = makeLabel(nowPlaying, "0:00", UDim2.fromOffset(45, 17), UDim2.new(1, -58, 0, 57), 9, COLORS.muted)
durationLabel.TextXAlignment = Enum.TextXAlignment.Right

local function formatTime(seconds)
    seconds = math.max(0, math.floor(tonumber(seconds) or 0))
    return string.format("%d:%02d", math.floor(seconds / 60), seconds % 60)
end

local function updateProgress()
    if not currentSound then
        progressFill.Size = UDim2.new(0, 0, 1, 0)
        progressKnob.Position = UDim2.new(0, 0, 0.5, 0)
        elapsedLabel.Text = "0:00"
        durationLabel.Text = "0:00"
        return
    end
    local length = currentSound.TimeLength
    local position = currentSound.TimePosition
    if length > 0 then
        local ratio = math.clamp(position / length, 0, 1)
        progressFill.Size = UDim2.new(ratio, 0, 1, 0)
        progressKnob.Position = UDim2.new(ratio, 0, 0.5, 0)
    end
    elapsedLabel.Text = formatTime(position)
    durationLabel.Text = formatTime(length)
end

local seeking = false
local function seekFromInput(input)
    if not currentSound or currentSound.TimeLength <= 0 then return end
    local width = math.max(1, progressBack.AbsoluteSize.X)
    local ratio = math.clamp((input.Position.X - progressBack.AbsolutePosition.X) / width, 0, 1)
    currentSound.TimePosition = ratio * currentSound.TimeLength
    updateProgress()
end
seekButton.InputBegan:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
        seeking = true
        seekFromInput(input)
    end
end)
UserInputService.InputChanged:Connect(function(input)
    if seeking and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
        seekFromInput(input)
    end
end)
UserInputService.InputEnded:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
        seeking = false
    end
end)
RunService.RenderStepped:Connect(function()
    if not seeking then updateProgress() end
end)

setStatus = function(message, isError)
    status.Text = tostring(message)
    status.TextColor3 = isError and COLORS.red or COLORS.muted
end

local currentTab = "Playlist"

local function clearRows()
    for _, child in ipairs(list:GetChildren()) do
        if child ~= layout then
            child:Destroy()
        end
    end
    list.CanvasPosition = Vector2.new(0, 0)
end

local function showEmpty(message)
    local empty = makeLabel(list, message, UDim2.new(1, -8, 0, 76), UDim2.fromOffset(4, 0), 13, COLORS.muted)
    empty.TextWrapped = true
    empty.TextXAlignment = Enum.TextXAlignment.Center
    empty.LayoutOrder = 1
end

local function stopCurrent()
    if currentSound then
        pcall(function() currentSound:Stop() end)
        pcall(function() currentSound:Destroy() end)
    end
    currentSound = nil
    currentPath = nil
    nowTitle.Text = "NOTHING PLAYING"
    updateProgress()
end

local function playTrack(track)
    if currentSound and currentPath == track.path then
        if currentSound.IsPlaying then
            currentSound:Pause()
            setStatus("Paused: " .. track.name)
        else
            if currentSound.TimeLength > 0 and currentSound.TimePosition >= currentSound.TimeLength - 0.15 then
                currentSound.TimePosition = 0
                currentSound:Play()
            else
                currentSound:Resume()
            end
            setStatus("Playing: " .. track.name)
        end
        return
    end

    stopCurrent()
    local assetOK, assetOrError = safeCall(fs.getcustomasset, track.path)
    if not assetOK or type(assetOrError) ~= "string" then
        setStatus("Couldn't load local audio: " .. tostring(assetOrError), true)
        return
    end

    local sound = Instance.new("Sound")
    sound.Name = SOUND_NAME
    sound.SoundId = assetOrError
    sound.Volume = 0.65
    sound.Looped = repeatCurrent
    sound.Parent = SoundService
    currentSound = sound
    currentPath = track.path
    nowTitle.Text = "NOW PLAYING  ·  " .. track.name
    updateRepeatButton()
    updateProgress()

    sound.Ended:Connect(function()
        if currentSound == sound then
            setStatus("Finished: " .. track.name)
            updateProgress()
        end
    end)

    local playOK, playError = pcall(function()
        sound:Play()
    end)
    if not playOK then
        stopCurrent()
        setStatus("Playback failed: " .. tostring(playError), true)
        return
    end

    setStatus("Playing: " .. track.name)
    task.delay(5, function()
        if currentSound == sound and sound.Parent and not sound.IsLoaded then
            setStatus("Audio is not loading. Check file format / Delta local-audio support.", true)
        end
    end)
end

local function addTrack(track)
    for _, saved in ipairs(playlist) do
        if saved.path == track.path then
            setStatus("Already in playlist: " .. track.name)
            return
        end
    end
    table.insert(playlist, {path = track.path, name = track.name})
    local ok, err = savePlaylist()
    if ok then
        setStatus("Added and saved: " .. track.name)
    else
        setStatus(err, true)
    end
end

local function removeTrack(index)
    local removed = playlist[index]
    if not removed then return end
    if currentPath == removed.path then
        stopCurrent()
    end
    table.remove(playlist, index)
    local ok, err = savePlaylist()
    if ok then
        setStatus("Removed: " .. removed.name)
    else
        setStatus(err, true)
    end
end

local render

local function createTrackRow(track, order, mode, playlistIndex)
    local row = Instance.new("Frame")
    row.Size = UDim2.new(1, -4, 0, 66)
    row.BackgroundColor3 = (currentPath == track.path) and Color3.fromRGB(31, 63, 53) or COLORS.row
    row.BorderSizePixel = 0
    row.LayoutOrder = order
    row.Parent = list
    corner(row, 13)

    local disc = Instance.new("Frame")
    disc.Size = UDim2.fromOffset(42, 42)
    disc.Position = UDim2.fromOffset(11, 12)
    disc.BackgroundColor3 = Color3.fromRGB(48, 75, 57)
    disc.BorderSizePixel = 0
    disc.Parent = row
    corner(disc, 12)
gradient(disc, Color3.fromRGB(39, 91, 70), Color3.fromRGB(28, 61, 72), 45)
    local discText = makeLabel(disc, "✦", UDim2.fromScale(1, 1), UDim2.fromScale(0, 0), 20, COLORS.green, Enum.Font.GothamBold)
    discText.TextXAlignment = Enum.TextXAlignment.Center

    local title = makeLabel(row, track.name, UDim2.new(1, -132, 0, 25), UDim2.fromOffset(62, 8), 13, COLORS.white, Enum.Font.GothamBold)
    title.TextTruncate = Enum.TextTruncate.AtEnd
    local subtitle = makeLabel(row, (currentPath == track.path) and "NOW PLAYING" or "LOCAL AUDIO FILE", UDim2.new(1, -132, 0, 18), UDim2.fromOffset(63, 36), 9, (currentPath == track.path) and COLORS.green or COLORS.muted, Enum.Font.GothamSemibold)
    subtitle.TextTruncate = Enum.TextTruncate.AtEnd

    if mode == "Add" then
        local plus = makeButton(row, "+", UDim2.fromOffset(38, 38), UDim2.new(1, -49, 0, 12), COLORS.green, Color3.fromRGB(8, 20, 12))
        plus.TextSize = 23
        plus.Activated:Connect(function()
            -- Keep the Add list visible so multiple tracks can be added quickly.
            addTrack(track)
        end)
    else
        local delete = makeButton(row, "×", UDim2.new(0, 34, 0, 34), UDim2.new(1, -43, 0, 14), Color3.fromRGB(67, 38, 38), COLORS.red)
        delete.TextSize = 21
        delete.Activated:Connect(function()
            removeTrack(playlistIndex)
            if currentTab == "Playlist" then
                -- Re-render after removal so row indices remain correct.
                task.defer(function()
                    if currentTab == "Playlist" and render then
                        render()
                    end
                end)
            end
        end)

        local play = makeButton(row, "▶", UDim2.new(0, 34, 0, 34), UDim2.new(1, -83, 0, 14), COLORS.green, Color3.fromRGB(8, 20, 12))
        play.TextSize = 14
        play.Activated:Connect(function()
            playTrack(track)
        end)
    end
end

render = function()
    clearRows()

    if currentTab == "Add" then
        addTab.BackgroundColor3 = COLORS.green
        addTab.TextColor3 = Color3.fromRGB(8, 20, 12)
        playlistTab.BackgroundColor3 = COLORS.row
        playlistTab.TextColor3 = COLORS.white

        local files, err = scanMusicFolder()
        if err then
            showEmpty(err)
            setStatus(err, true)
            return
        end
        if #files == 0 then
            showEmpty("No songs found yet. Put MP3, OGG, WAV or M4A files inside:\n" .. MUSIC_DIR .. "\nThen tap Refresh.")
            setStatus("Waiting for audio files in " .. MUSIC_DIR)
            return
        end
        for index, track in ipairs(files) do
            createTrackRow(track, index, "Add")
        end
        setStatus(tostring(#files) .. " local audio file(s) found")
    else
        playlistTab.BackgroundColor3 = COLORS.green
        playlistTab.TextColor3 = Color3.fromRGB(8, 20, 12)
        addTab.BackgroundColor3 = COLORS.row
        addTab.TextColor3 = COLORS.white

        if #playlist == 0 then
            showEmpty("Your playlist is empty. Open Add Songs to import music from your Music folder.")
            setStatus("0 songs saved")
            return
        end
        for index, track in ipairs(playlist) do
            createTrackRow(track, index, "Playlist", index)
        end
        setStatus(tostring(#playlist) .. " song(s) saved on this device")
    end
end

-- Button for rescanning the folder; placed in the header area of the list.
local refreshButton = makeButton(panel, "↻  SCAN FILES", UDim2.fromOffset(112, 29), UDim2.new(1, -128, 0, 153), COLORS.row, COLORS.white)
refreshButton.TextSize = 10
refreshButton.Activated:Connect(function()
    if currentTab == "Add" then
        render()
    else
        currentTab = "Add"
        render()
    end
end)

addTab.Activated:Connect(function()
    currentTab = "Add"
    render()
end)
playlistTab.Activated:Connect(function()
    currentTab = "Playlist"
    render()
end)

toggle.Activated:Connect(function()
    panel.Visible = not panel.Visible
    panelShadow.Visible = panel.Visible
    if panel.Visible then
        render()
    end
end)

-- Start with the UI closed; the floating green button opens it.
currentTab = "Playlist"
render()

-- Make toggle draggable on touch / mouse without interfering with button taps.
do
    local dragging = false
    local dragStart = nil
    local startPosition = nil
    local dragInput = nil

    toggle.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            dragging = true
            dragStart = input.Position
            startPosition = toggle.Position
            dragInput = input
        end
    end)

    UserInputService.InputChanged:Connect(function(input)
        if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
            local delta = input.Position - dragStart
            toggle.Position = UDim2.new(startPosition.X.Scale, startPosition.X.Offset + delta.X, startPosition.Y.Scale, startPosition.Y.Offset + delta.Y)
        end
    end)

    UserInputService.InputEnded:Connect(function(input)
        if input == dragInput or input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            dragging = false
            dragInput = nil
        end
    end)
end

-- Keep the panel and toggle alive across character respawns; the executor reruns it after rejoin.
print("[NOVA Music] Ready. Music folder: " .. MUSIC_DIR)
