--[[
	Zeus Ultimation - Murder Mystery 2 helper for Delta (Android/iOS)
	Single file, no external libraries, no hooks, no remote calls.
	Everything MM2-specific that can change with an update lives in CONFIG.
]]

----------------------------------------------------------------------
-- Re-execution guard (the only global touched: one key in getgenv())
----------------------------------------------------------------------
local env
do
	local ok, g = pcall(function() return getgenv and getgenv() end)
	if ok and type(g) == "table" then env = g else env = _G end
end

local FLAG = "__ZeusUltimation"
local previousMemory = nil
do
	local old = env[FLAG]
	if type(old) == "table" then
		previousMemory = old.Memory
		if type(old.Unload) == "function" then pcall(old.Unload) end
	end
	env[FLAG] = nil
end

----------------------------------------------------------------------
-- CONFIG
----------------------------------------------------------------------
local CONFIG = {
	Version = "2.0.0",
	GuiName = "Zeus_UI",
	EspGuiName = "Zeus_ESP",
	RenderStepName = "Zeus_Render",
	SaveFolder = "ZeusUltimation",
	SaveFile = "ZeusUltimation/config.json",
	AutoLoadConfig = true,

	-- v2: remote/mechanism name PATTERNS used only to pick among runtime-detected
	-- instances (RemoteEvent/RemoteFunction found as descendants of the actual
	-- Gun/Knife tool on this server). These are substrings to match against names
	-- that already exist in the game, never hardcoded remote names of our own.
	GunRemoteNamePatterns = { "fire", "shoot", "bullet", "shot", "shootbullet" },
	KnifeRemoteNamePatterns = { "stab", "kill", "hit", "attack", "slash" },

	ZButtonSize = 68,
	ZButtonMin = 48,
	ZButtonMax = 110,
	ShootButtonSize = 90,
	ShootButtonMin = 50,
	ShootButtonMax = 160,
	HitboxMin = 1,
	HitboxMax = 10,
	KillAllDelayMin = 0.3,
	KillAllDelayMax = 3,
	KillApproachRange = 10,       -- how close KillAll/KillSelected walk in before attacking (studs)
	KillApproachSpeed = 34,       -- studs/sec, client-side approach walk for kill features
	KillPerTargetTimeout = 6,     -- seconds before KillAll gives up on one target and moves on
	ShootCooldown = 0.35,
	ShootPredictionMax = 1,       -- seconds, upper bound for the lead-time slider
	AutoGrabCooldownSeconds = 2,

	-- MM2 names. Knife/Gun tool names and CoinContainer/Coin_Server/CoinVisual match
	-- what public MM2 scripts use; GunDrop is NOT confirmed by a source I could read.
	-- Re-check all of these after a game update.
	KnifeToolName = "Knife",
	GunToolName = "Gun",
	GunDropName = "GunDrop",
	CoinContainerName = "CoinContainer",
	CoinPartNames = { Coin_Server = true },
	CoinVisualChildName = "CoinVisual", -- enforced only if at least one coin has it
	CoinNameContains = "",              -- lowercase substring fallback, "" = disabled
	LobbyModelName = "Lobby",
	MapSpawnsFolderName = "Spawns",
	AimPartNames = { "UpperTorso", "Torso", "HumanoidRootPart" },

	RolePollInterval = 0.5,
	RoundEndGraceSeconds = 4,
	EspInterval = 0.15,
	CoinEspInterval = 0.3,
	CoinEspMax = 25,
	CollectorMaxRange = 600,
	CollectorBlacklistSeconds = 20,
	AimLosInterval = 0.1,
	GrabGunWaitSeconds = 1.5,
	GrabGunMurdererClearance = 20,
	ServerHopMaxPages = 3,
	ServerHopMinPlayers = 6,
	ToastSeconds = 3,
	MaxToasts = 4,

	WindowW = 560,
	WindowH = 360,
}

local Theme = {
	Bg = Color3.fromRGB(14, 15, 20),
	Panel = Color3.fromRGB(21, 23, 31),
	Elev = Color3.fromRGB(30, 33, 44),
	Off = Color3.fromRGB(52, 56, 72),
	Stroke = Color3.fromRGB(46, 50, 66),
	Text = Color3.fromRGB(236, 238, 245),
	Sub = Color3.fromRGB(150, 156, 172),
	Accent = Color3.fromRGB(255, 196, 45),
	Secondary = Color3.fromRGB(0, 170, 255),
	Danger = Color3.fromRGB(220, 70, 70),
	RoleColors = {
		Murderer = Color3.fromRGB(235, 64, 52),
		Sheriff = Color3.fromRGB(52, 120, 255),
		Innocent = Color3.fromRGB(60, 220, 110),
	},
	GunColor = Color3.fromRGB(255, 200, 0),
	CoinColor = Color3.fromRGB(255, 215, 0),
	Disabled = Color3.fromRGB(90, 93, 104),
	Success = Color3.fromRGB(60, 220, 110),
	Warn = Color3.fromRGB(255, 196, 45),
	Info = Color3.fromRGB(0, 170, 255),
	Err = Color3.fromRGB(220, 70, 70),
}

----------------------------------------------------------------------
-- Services
----------------------------------------------------------------------
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")
local Lighting = game:GetService("Lighting")
local HttpService = game:GetService("HttpService")
local TeleportService = game:GetService("TeleportService")
local GuiService = game:GetService("GuiService")
local Workspace = game:GetService("Workspace")
local CoreGui = nil
pcall(function() CoreGui = game:GetService("CoreGui") end)

local LocalPlayer = Players.LocalPlayer
if not LocalPlayer then
	Players:GetPropertyChangedSignal("LocalPlayer"):Wait()
	LocalPlayer = Players.LocalPlayer
end

----------------------------------------------------------------------
-- Executor capability detection
----------------------------------------------------------------------
local function exfn(name)
	local sources = { env }
	pcall(function() if getfenv then sources[#sources + 1] = getfenv(0) end end)
	for _, src in ipairs(sources) do
		local ok, v = pcall(function() return src[name] end)
		if ok and type(v) == "function" then return v end
	end
	return nil
end

local Caps = {
	writefile = exfn("writefile"),
	readfile = exfn("readfile"),
	isfile = exfn("isfile"),
	makefolder = exfn("makefolder"),
	isfolder = exfn("isfolder"),
	gethui = exfn("gethui"),
	firetouchinterest = exfn("firetouchinterest"),
	setclipboard = exfn("setclipboard") or exfn("toclipboard"),
	request = exfn("request") or exfn("http_request"),
	protectgui = exfn("protectgui"),
	queue_on_teleport = exfn("queue_on_teleport"),
	hookmetamethod = exfn("hookmetamethod"),
}
if not Caps.request then
	pcall(function() if syn and type(syn.request) == "function" then Caps.request = syn.request end end)
end
if not Caps.protectgui then
	pcall(function() if syn and type(syn.protect_gui) == "function" then Caps.protectgui = syn.protect_gui end end)
end

----------------------------------------------------------------------
-- Settings / State
----------------------------------------------------------------------
local Defaults = {
	NotifyRoles = true,
	EspMurderer = true, EspSheriff = true, EspInnocent = true, EspDistance = 500,
	EspGun = true, EspCoins = false, CoinEspDistance = 200,
	CoinCollect = false, CoinSpeed = 40,
	WalkSpeedOn = false, WalkSpeed = 24,
	JumpPowerOn = false, JumpPower = 70,
	InfiniteJump = false, Noclip = false, Fly = false, FlySpeed = 60, ClickTp = false,
	Reach = false, ReachRange = 15, StabInterval = 0.9,
	AimOn = false, AimFov = 25, AimStrength = 0.25,
	Fullbright = false, FovOn = false, Fov = 90, NoFog = false, FpsBoost = false,
	AntiAfk = true,
	UiScale = 1,

	-- v2
	AutoGrabGunOn = false,
	ZButtonSize = 68,
	ShootButtonSize = 90,
	AutoBulletOn = false,
	PredictStrength = 0.3,
	GravityComp = false,
	GravityCompAmount = 2,
	WallCheck = true,
	HitboxSize = 1,
	AimPartChoice = "HumanoidRootPart",
	KillAllOn = false,
	KillAllDelay = 1,
	KillSelectedChase = false,
}
local Settings = {}
for k, v in pairs(Defaults) do Settings[k] = v end

local Registry = {}   -- key -> {get=function, set=function}
local Connections = {}
local TrackedInstances = {}
local AccentBinds = {}
local AccentCallbacks = {}

local State = {
	Running = true,
	Roles = {},
	Murderer = nil,
	Sheriff = nil,
	RoundActive = false,
	NoKnifeSince = nil,
	RoundHadSheriff = false,
	Coins = {},
	CoinCount = 0,
	CoinContainer = nil,
	CoinVisualSeen = false,
	CoinBlacklist = {},
	GunDrop = nil,
	LastErr = {},
	Memory = previousMemory,
	SelectedPlayer = nil,
	SpectateTarget = nil,
	WindowOpen = false,
	Minimized = false,
	FlyVertical = 0,
	GrabbingGun = false,
	WarnedNoFti = false,

	-- v2
	ZButtonPos = nil,          -- UDim2, saved/restored
	ShootButtonPos = nil,      -- UDim2, saved/restored
	GunMechanism = nil,        -- { kind = "remote"|"activate", name = string|nil }
	KnifeMechanism = nil,      -- { kind = "remote"|"activate", name = string|nil }
	LastShoot = 0,
	LastAutoGrab = 0,
	HitboxOrig = nil,          -- { part = BasePart, size = Vector3, canCollide = bool, transparency = n }
	HitboxTargetPlayer = nil,
	KillAllActive = false,
	KillAllCount = 0,
	KillAllCurrent = nil,
	KillSelectedActive = false,
	SelectedPlayer2 = nil,     -- Kill Selected dropdown choice (separate from Teleport's)
	Diagnostics = {},         -- name -> true/false/string, filled by F.runDiagnostics
}

local Notify = function() end -- replaced once the toast system exists

local U = {}   -- utils
local F = {}   -- features
local UI = {}  -- ui

----------------------------------------------------------------------
-- Utils
----------------------------------------------------------------------
function U.safe(name, fn, ...)
	local ok, err = pcall(fn, ...)
	if not ok then
		local now = os.clock()
		if (State.LastErr[name] or -100) + 10 < now then
			State.LastErr[name] = now
			warn("[Zeus] " .. tostring(name) .. ": " .. tostring(err))
			Notify(tostring(name) .. " error (see console)", "err")
		end
	end
	return ok
end

function U.connect(name, signal, fn)
	local c = signal:Connect(function(...) U.safe(name, fn, ...) end)
	Connections[#Connections + 1] = c
	return c
end

function U.trackInst(inst)
	TrackedInstances[#TrackedInstances + 1] = inst
	return inst
end

function U.spawnLoop(name, interval, fn)
	task.spawn(function()
		while State.Running do
			U.safe(name, fn)
			task.wait(interval)
		end
	end)
end

function U.clamp(n, a, b)
	if n < a then return a elseif n > b then return b end
	return n
end

function U.new(class, props, children)
	local inst = Instance.new(class)
	local parent = nil
	if props then
		for k, v in pairs(props) do
			if k == "Parent" then parent = v else inst[k] = v end
		end
	end
	if children then
		for _, c in ipairs(children) do c.Parent = inst end
	end
	if parent then inst.Parent = parent end
	return inst
end
local new = U.new

function U.tween(inst, props, t, style, dir)
	local tw = TweenService:Create(inst, TweenInfo.new(t or 0.2, style or Enum.EasingStyle.Quad, dir or Enum.EasingDirection.Out), props)
	tw:Play()
	return tw
end
local tween = U.tween

function U.getHum(p)
	local c = p and p.Character
	return c and c:FindFirstChildOfClass("Humanoid")
end
function U.getHRP(p)
	local c = p and p.Character
	return c and c:FindFirstChild("HumanoidRootPart")
end
function U.isAlive(p)
	local h = U.getHum(p)
	return h ~= nil and h.Health > 0 and U.getHRP(p) ~= nil
end
function U.name(p)
	if p.DisplayName and p.DisplayName ~= "" then return p.DisplayName end
	return p.Name
end

function U.getPart(inst)
	if not inst then return nil end
	if inst:IsA("BasePart") then return inst end
	if inst:IsA("Model") and inst.PrimaryPart then return inst.PrimaryPart end
	return inst:FindFirstChildWhichIsA("BasePart", true)
end

function U.teleportTo(cf)
	local hrp = U.getHRP(LocalPlayer)
	if not hrp then return false end
	hrp.CFrame = cf
	hrp.AssemblyLinearVelocity = Vector3.zero
	return true
end

function U.getUiParent()
	if Caps.gethui then
		local ok, h = pcall(Caps.gethui)
		if ok and typeof(h) == "Instance" then return h end
	end
	if CoreGui then
		local ok = pcall(function()
			local f = Instance.new("Folder")
			f.Parent = CoreGui
			f:Destroy()
		end)
		if ok then return CoreGui end
	end
	return LocalPlayer:WaitForChild("PlayerGui", 10)
end

-- remove leftovers from a previous run whose flag was lost
do
	local roots = {}
	pcall(function() if Caps.gethui then roots[#roots + 1] = Caps.gethui() end end)
	if CoreGui then roots[#roots + 1] = CoreGui end
	pcall(function() roots[#roots + 1] = LocalPlayer:FindFirstChild("PlayerGui") end)
	for _, root in ipairs(roots) do
		pcall(function()
			for _, n in ipairs({ CONFIG.GuiName, CONFIG.EspGuiName }) do
				local o = root:FindFirstChild(n)
				while o do
					o:Destroy()
					o = root:FindFirstChild(n)
				end
			end
		end)
	end
end

----------------------------------------------------------------------
-- Detection: runtime discovery of the Gun/Knife "fire" mechanism.
-- We never hardcode a remote name. We only look at what the Gun/Knife tool
-- actually contains on THIS server and pick a candidate by generic name
-- patterns in CONFIG. If nothing matches, we fall back to Tool:Activate(),
-- which is a real client action but is not proven to register a server hit;
-- that is reported honestly in the mechanism's status, not hidden.
----------------------------------------------------------------------
function U.findToolInstance(toolName)
	local char = LocalPlayer.Character
	local t = char and char:FindFirstChild(toolName)
	if t and t:IsA("Tool") then return t end
	local bp = LocalPlayer:FindFirstChildOfClass("Backpack")
	t = bp and bp:FindFirstChild(toolName)
	if t and t:IsA("Tool") then return t end
	return nil
end

function U.findRemoteLike(tool, patterns)
	if not tool then return nil end
	local best, bestScore = nil, 0
	for _, d in ipairs(tool:GetDescendants()) do
		if d:IsA("RemoteEvent") or d:IsA("RemoteFunction") then
			local lname = string.lower(d.Name)
			for _, pat in ipairs(patterns) do
				if string.find(lname, pat, 1, true) then
					-- prefer the longest matching pattern as the stronger signal
					if #pat > bestScore then
						best, bestScore = d, #pat
					end
				end
			end
		end
	end
	return best
end

function F.detectMechanism(toolName, patterns, stateKey, diagKey)
	local tool = U.findToolInstance(toolName)
	if not tool then
		State[stateKey] = nil
		State.Diagnostics[diagKey] = "no " .. toolName .. " tool found yet"
		return nil
	end
	local remote = U.findRemoteLike(tool, patterns)
	if remote then
		State[stateKey] = { kind = "remote", class = remote.ClassName, name = remote.Name, instance = remote }
		State.Diagnostics[diagKey] = remote.ClassName .. " '" .. remote.Name .. "' (pattern match)"
	else
		State[stateKey] = { kind = "activate" }
		State.Diagnostics[diagKey] = "no matching remote under " .. toolName .. "; falling back to Activate() (hit registration unconfirmed)"
	end
	return State[stateKey]
end

-- Fires a detected mechanism. extraArgs is an array of arguments forwarded to
-- FireServer/InvokeServer after an optional first positional target argument.
-- Returns true if something was actually fired/activated, false otherwise.
function F.fireMechanism(mech, tool, target)
	if not mech or not tool then return false end
	if mech.kind == "remote" and mech.instance and mech.instance.Parent then
		if mech.instance:IsA("RemoteEvent") then
			pcall(function() mech.instance:FireServer(target) end)
			return true
		elseif mech.instance:IsA("RemoteFunction") then
			pcall(function() mech.instance:InvokeServer(target) end)
			return true
		end
	end
	-- fallback: real client action, but whether the server accepts it is unknown
	local ok = pcall(function() tool:Activate() end)
	return ok
end

function F.runDiagnostics()
	F.detectMechanism(CONFIG.GunToolName, CONFIG.GunRemoteNamePatterns, "GunMechanism", "GunMechanism")
	F.detectMechanism(CONFIG.KnifeToolName, CONFIG.KnifeRemoteNamePatterns, "KnifeMechanism", "KnifeMechanism")
	State.Diagnostics.KnifeTool = U.findToolInstance(CONFIG.KnifeToolName) and "found" or "not found (check Backpack/Character)"
	State.Diagnostics.GunTool = U.findToolInstance(CONFIG.GunToolName) and "found" or "not found (check Backpack/Character)"
	State.Diagnostics.GunDrop = (State.GunDrop and State.GunDrop.Parent) and "present" or "not present"
	State.Diagnostics.CoinContainer = State.CoinContainer and (State.CoinContainer.Parent and State.CoinContainer:GetFullName() or "found, unparented") or "not found yet"
	State.Diagnostics.RoundActive = tostring(State.RoundActive)
end

----------------------------------------------------------------------
-- Roles / round state
----------------------------------------------------------------------
function U.hasTool(player, toolName)
	local c = player.Character
	if c then
		local t = c:FindFirstChild(toolName)
		if t and t:IsA("Tool") then return true end
	end
	local bp = player:FindFirstChildOfClass("Backpack")
	if bp then
		local t = bp:FindFirstChild(toolName)
		if t and t:IsA("Tool") then return true end
	end
	return false
end

function F.endRound()
	State.Roles = {}
	State.Murderer, State.Sheriff = nil, nil
	State.RoundActive = false
	State.NoKnifeSince = nil
	State.RoundHadSheriff = false
	State.CoinBlacklist = {}
	State.GrabbingGun = false
	State.KillAllActive = false
	State.KillSelectedActive = false
	State.KillAllCurrent = nil
	F.restoreHitbox()
	Notify("Round ended", "info")
end

function F.assignRole(p, role)
	if State.Roles[p] == role then return end
	State.Roles[p] = role
	if role == "Sheriff" then
		for q, r in pairs(State.Roles) do
			if q ~= p and r == "Sheriff" then State.Roles[q] = nil end
		end
	end
	if not Settings.NotifyRoles then
		if role == "Sheriff" then State.RoundHadSheriff = true end
		return
	end
	if role == "Murderer" then
		if p == LocalPlayer then Notify("You are the Murderer", "warn")
		else Notify("Murderer: " .. U.name(p), "warn") end
	elseif role == "Sheriff" then
		local label = State.RoundHadSheriff and "Gun holder: " or "Sheriff: "
		if p == LocalPlayer then Notify("You hold the gun", "ok")
		else Notify(label .. U.name(p), "info") end
		State.RoundHadSheriff = true
	end
end

function F.updateRoles()
	local anyKnife = false
	local list = Players:GetPlayers()
	for _, p in ipairs(list) do
		if U.hasTool(p, CONFIG.KnifeToolName) then anyKnife = true break end
	end
	if anyKnife or State.RoundActive then
		for _, p in ipairs(list) do
			if U.hasTool(p, CONFIG.KnifeToolName) then
				F.assignRole(p, "Murderer")
			elseif U.hasTool(p, CONFIG.GunToolName) then
				F.assignRole(p, "Sheriff")
			end
		end
	end
	local now = os.clock()
	if anyKnife then
		State.NoKnifeSince = nil
		State.RoundActive = true
	elseif State.RoundActive then
		State.NoKnifeSince = State.NoKnifeSince or now
		if now - State.NoKnifeSince >= CONFIG.RoundEndGraceSeconds then F.endRound() end
	end
	State.Murderer, State.Sheriff = nil, nil
	for p, r in pairs(State.Roles) do
		if p.Parent == Players then
			if r == "Murderer" then State.Murderer = p elseif r == "Sheriff" then State.Sheriff = p end
		else
			State.Roles[p] = nil
		end
	end
end

----------------------------------------------------------------------
-- World tracking: coins and dropped gun
----------------------------------------------------------------------
function U.containerAncestor(inst)
	local a = inst.Parent
	while a and a ~= Workspace do
		if a.Name == CONFIG.CoinContainerName then return a end
		a = a.Parent
	end
	return nil
end

function F.onWorldAdded(inst)
	local name = inst.Name
	if name == CONFIG.GunDropName then
		State.GunDrop = inst
		task.spawn(F.autoGrabCheck)
		return
	end
	if inst:IsA("Tool") and name == CONFIG.GunToolName and inst.Parent and not Players:GetPlayerFromCharacter(inst.Parent) then
		State.GunDrop = inst
		task.spawn(F.autoGrabCheck)
		return
	end
	if not inst:IsA("BasePart") then return end
	local isCoin, container = false, nil
	if CONFIG.CoinPartNames[name] then
		isCoin = true
		container = U.containerAncestor(inst) or inst.Parent
	else
		local p = inst.Parent
		if p and p.Name == CONFIG.CoinContainerName then
			isCoin, container = true, p
		elseif CONFIG.CoinNameContains ~= "" and string.find(string.lower(name), CONFIG.CoinNameContains, 1, true)
			and p and not State.Coins[p] and not Players:GetPlayerFromCharacter(p) and not p:IsA("Tool") then
			isCoin, container = true, p
		end
	end
	if isCoin then
		if Players:GetPlayerFromCharacter(inst.Parent) then return end
		if not State.Coins[inst] then
			State.Coins[inst] = true
			State.CoinCount = State.CoinCount + 1
		end
		State.CoinContainer = container
		if inst:FindFirstChild(CONFIG.CoinVisualChildName) then State.CoinVisualSeen = true end
	end
end

function F.onWorldRemoving(inst)
	if inst == State.GunDrop then State.GunDrop = nil end
	if State.Coins[inst] then
		State.Coins[inst] = nil
		State.CoinCount = math.max(0, State.CoinCount - 1)
		State.CoinBlacklist[inst] = nil
		if State.CoinCount == 0 then State.CoinContainer = nil end
	end
end

function F.coinCollectible(coin)
	if not coin.Parent then return false end
	if CONFIG.CoinVisualChildName ~= "" then
		if coin:FindFirstChild(CONFIG.CoinVisualChildName) then
			State.CoinVisualSeen = true
			return true
		end
		if State.CoinVisualSeen then return false end
	end
	return true
end

----------------------------------------------------------------------
-- ESP
----------------------------------------------------------------------
local EspGui = nil
local PlayerEsp = {}
local GunEsp = nil
local CoinPool = {}

function F.makeBillboard(width, height, offsetY)
	local bb = new("BillboardGui", {
		Size = UDim2.fromOffset(width, height),
		StudsOffset = Vector3.new(0, offsetY, 0),
		AlwaysOnTop = true,
		LightInfluence = 0,
		ResetOnSpawn = false,
		Parent = EspGui,
	})
	local lbl = new("TextLabel", {
		BackgroundTransparency = 1,
		Size = UDim2.fromScale(1, 1),
		Font = Enum.Font.GothamBold,
		TextSize = 12,
		TextColor3 = Color3.new(1, 1, 1),
		TextStrokeTransparency = 0.35,
		TextWrapped = true,
		Text = "",
		Parent = bb,
	})
	return bb, lbl
end

function F.destroyPlayerEsp(p)
	local e = PlayerEsp[p]
	if not e then return end
	pcall(function() e.hl:Destroy() end)
	pcall(function() e.gui:Destroy() end)
	PlayerEsp[p] = nil
end

function F.ensurePlayerEsp(p, char, hrp)
	local e = PlayerEsp[p]
	if e and (e.char ~= char or not e.hl.Parent or not e.gui.Parent) then
		F.destroyPlayerEsp(p)
		e = nil
	end
	if not e then
		local hl = new("Highlight", {
			Adornee = char,
			FillTransparency = 0.65,
			OutlineTransparency = 0,
			DepthMode = Enum.HighlightDepthMode.AlwaysOnTop,
			Parent = EspGui,
		})
		local gui, lbl = F.makeBillboard(150, 34, 3.2)
		gui.Adornee = hrp
		e = { hl = hl, gui = gui, text = lbl, char = char }
		PlayerEsp[p] = e
	end
	return e
end

function F.updateEsp()
	if not EspGui then return end
	local cam = Workspace.CurrentCamera
	local myHrp = U.getHRP(LocalPlayer)
	local origin = (myHrp and myHrp.Position) or (cam and cam.CFrame.Position)
	local seen = {}
	if origin then
		for _, p in ipairs(Players:GetPlayers()) do
			if p ~= LocalPlayer then
				local role = State.Roles[p] or "Innocent"
				local hrp = U.getHRP(p)
				if State.RoundActive and Settings["Esp" .. role] and hrp and U.isAlive(p) then
					local dist = (hrp.Position - origin).Magnitude
					if dist <= Settings.EspDistance then
						local e = F.ensurePlayerEsp(p, p.Character, hrp)
						local col = Theme.RoleColors[role]
						e.hl.FillColor = col
						e.hl.OutlineColor = col
						e.text.TextColor3 = col
						e.text.Text = U.name(p) .. " [" .. role .. "]\n" .. math.floor(dist) .. "m"
						seen[p] = true
					end
				end
			end
		end
	end
	for p in pairs(PlayerEsp) do
		if not seen[p] then F.destroyPlayerEsp(p) end
	end

	-- dropped gun
	local drop = State.GunDrop
	local part = (drop and drop.Parent) and U.getPart(drop) or nil
	if Settings.EspGun and part and origin then
		if GunEsp and (GunEsp.target ~= drop or not GunEsp.hl.Parent or not GunEsp.gui.Parent) then
			pcall(function() GunEsp.hl:Destroy() GunEsp.gui:Destroy() end)
			GunEsp = nil
		end
		if not GunEsp then
			local hl = new("Highlight", {
				Adornee = (drop:IsA("BasePart") or drop:IsA("Model")) and drop or part,
				FillColor = Theme.GunColor, OutlineColor = Theme.GunColor,
				FillTransparency = 0.4, OutlineTransparency = 0,
				DepthMode = Enum.HighlightDepthMode.AlwaysOnTop,
				Parent = EspGui,
			})
			local gui, lbl = F.makeBillboard(110, 30, 2)
			gui.Adornee = part
			lbl.TextColor3 = Theme.GunColor
			GunEsp = { hl = hl, gui = gui, text = lbl, target = drop }
		end
		GunEsp.text.Text = "GUN\n" .. math.floor((part.Position - origin).Magnitude) .. "m"
	elseif GunEsp then
		pcall(function() GunEsp.hl:Destroy() GunEsp.gui:Destroy() end)
		GunEsp = nil
	end
end

function F.updateCoinEsp()
	if not EspGui then return end
	local cam = Workspace.CurrentCamera
	local myHrp = U.getHRP(LocalPlayer)
	local origin = (myHrp and myHrp.Position) or (cam and cam.CFrame.Position)
	local list = {}
	if Settings.EspCoins and origin then
		for coin in pairs(State.Coins) do
			if F.coinCollectible(coin) then
				local d = (coin.Position - origin).Magnitude
				if d <= Settings.CoinEspDistance then list[#list + 1] = { coin = coin, d = d } end
			end
		end
		table.sort(list, function(a, b) return a.d < b.d end)
	end
	for i = 1, CONFIG.CoinEspMax do
		local entry = CoinPool[i]
		local item = list[i]
		if item then
			if not entry or not entry.gui.Parent then
				local gui = new("BillboardGui", {
					Size = UDim2.fromOffset(16, 16), AlwaysOnTop = true, LightInfluence = 0,
					ResetOnSpawn = false, Parent = EspGui,
				})
				new("Frame", {
					Size = UDim2.fromScale(1, 1), BackgroundColor3 = Theme.CoinColor,
					BorderSizePixel = 0, Parent = gui,
				}, { new("UICorner", { CornerRadius = UDim.new(1, 0) }), new("UIStroke", { Color = Color3.new(0, 0, 0), Thickness = 1 }) })
				entry = { gui = gui }
				CoinPool[i] = entry
			end
			entry.gui.Adornee = item.coin
			entry.gui.Enabled = true
		elseif entry and entry.gui.Parent then
			entry.gui.Adornee = nil
			entry.gui.Enabled = false
		end
	end
end

----------------------------------------------------------------------
-- Coin collector / gun grab
----------------------------------------------------------------------
local Collector = { target = nil, since = 0, limit = 0, near = nil, fired = false }

function F.blacklistCoin(coin)
	State.CoinBlacklist[coin] = os.clock() + CONFIG.CollectorBlacklistSeconds
end

function F.pickCoin(origin)
	local best, bestD = nil, nil
	local now = os.clock()
	for coin in pairs(State.Coins) do
		if F.coinCollectible(coin) then
			local bl = State.CoinBlacklist[coin]
			if not (bl and bl > now) then
				local d = (coin.Position - origin).Magnitude
				if d <= CONFIG.CollectorMaxRange and (not bestD or d < bestD) then
					best, bestD = coin, d
				end
			end
		end
	end
	return best, bestD
end

function F.collectorStep(dt)
	if not Settings.CoinCollect then
		Collector.target = nil
		return
	end
	local hum, hrp = U.getHum(LocalPlayer), U.getHRP(LocalPlayer)
	if not hum or not hrp or hum.Health <= 0 or hum.Sit or State.GrabbingGun then return end
	if hrp.Position.Y < Workspace.FallenPartsDestroyHeight + 20 then return end
	local t = Collector.target
	local bl = t and State.CoinBlacklist[t]
	if not t or not t.Parent or (bl and bl > os.clock()) or not F.coinCollectible(t) then
		local c, d = F.pickCoin(hrp.Position)
		Collector.target = c
		Collector.since = os.clock()
		Collector.limit = c and ((d or 0) / math.max(Settings.CoinSpeed, 1) + 5) or 0
		Collector.near, Collector.fired = nil, false
		t = c
	end
	if not t then return end
	local pos = hrp.Position
	local delta = t.Position - pos
	local dist = delta.Magnitude
	if dist > 1.5 then
		local step = math.min(dist, Settings.CoinSpeed * dt)
		hrp.CFrame = CFrame.new(pos + delta.Unit * step) * (hrp.CFrame - hrp.CFrame.Position)
		hrp.AssemblyLinearVelocity = Vector3.zero
	else
		if not Collector.fired and Caps.firetouchinterest then
			Collector.fired = true
			pcall(Caps.firetouchinterest, hrp, t, 0)
			pcall(Caps.firetouchinterest, hrp, t, 1)
		end
		Collector.near = Collector.near or os.clock()
		if os.clock() - Collector.near > 0.7 then
			F.blacklistCoin(t)
			Collector.target = nil
		end
	end
	if Collector.target and os.clock() - Collector.since > Collector.limit then
		F.blacklistCoin(Collector.target)
		Collector.target = nil
	end
end

function F.grabGun()
	if State.GrabbingGun then Notify("Already grabbing", "warn") return end
	local drop = State.GunDrop
	local part = (drop and drop.Parent) and U.getPart(drop) or nil
	if not part then Notify("No dropped gun detected", "warn") return end
	local hum, hrp = U.getHum(LocalPlayer), U.getHRP(LocalPlayer)
	if not hum or not hrp or hum.Health <= 0 then Notify("Character not ready", "warn") return end
	if State.Roles[LocalPlayer] == "Murderer" then Notify("Murderer cannot take the gun", "warn") return end
	if part.Position.Y < Workspace.FallenPartsDestroyHeight + 10 then Notify("Gun is over the void, skipped", "warn") return end
	local m = State.Murderer
	local mh = m and m ~= LocalPlayer and U.getHRP(m)
	if mh and U.isAlive(m) and (mh.Position - part.Position).Magnitude < CONFIG.GrabGunMurdererClearance then
		Notify("Murderer is next to the gun, skipped", "warn")
		return
	end
	State.GrabbingGun = true
	task.spawn(function()
		local original = hrp.CFrame
		U.safe("grabGun", function()
			hrp.CFrame = CFrame.new(part.Position + Vector3.new(0, 2, 0))
			hrp.AssemblyLinearVelocity = Vector3.zero
			if Caps.firetouchinterest then
				pcall(Caps.firetouchinterest, hrp, part, 0)
				pcall(Caps.firetouchinterest, hrp, part, 1)
			end
			local deadline = os.clock() + CONFIG.GrabGunWaitSeconds
			while os.clock() < deadline and State.Running do
				if U.hasTool(LocalPlayer, CONFIG.GunToolName) or not part.Parent then break end
				task.wait(0.05)
			end
			local got = U.hasTool(LocalPlayer, CONFIG.GunToolName)
			local h2, r2 = U.getHum(LocalPlayer), U.getHRP(LocalPlayer)
			if h2 and r2 and h2.Health > 0 then
				r2.CFrame = original
				r2.AssemblyLinearVelocity = Vector3.zero
			end
			Notify(got and "Gun picked up" or "Gun not picked up", got and "ok" or "warn")
		end)
		State.GrabbingGun = false
	end)
end

----------------------------------------------------------------------
-- Movement
----------------------------------------------------------------------
local HumOrig = setmetatable({}, { __mode = "k" })
local Noclip = { parts = {}, orig = {}, nextRefresh = 0 }
local Fly = { bv = nil, bg = nil, hum = nil }

function F.applyMovementStats()
	local hum = U.getHum(LocalPlayer)
	if not hum then return end
	local o = HumOrig[hum]
	if not o then
		o = { ws = hum.WalkSpeed, jp = hum.JumpPower, uj = hum.UseJumpPower, wsSet = false, jpSet = false }
		HumOrig[hum] = o
	end
	if Settings.WalkSpeedOn then
		if hum.WalkSpeed ~= Settings.WalkSpeed then hum.WalkSpeed = Settings.WalkSpeed end
		o.wsSet = true
	elseif o.wsSet then
		hum.WalkSpeed = o.ws
		o.wsSet = false
	end
	if Settings.JumpPowerOn then
		if not hum.UseJumpPower then hum.UseJumpPower = true end
		if hum.JumpPower ~= Settings.JumpPower then hum.JumpPower = Settings.JumpPower end
		o.jpSet = true
	elseif o.jpSet then
		hum.UseJumpPower = o.uj
		hum.JumpPower = o.jp
		o.jpSet = false
	end
end

function F.restoreMovement()
	for hum, o in pairs(HumOrig) do
		if hum.Parent then
			if o.wsSet then hum.WalkSpeed = o.ws end
			if o.jpSet then hum.UseJumpPower = o.uj hum.JumpPower = o.jp end
		end
	end
end

function F.noclipStep()
	if not Settings.Noclip then return end
	local char = LocalPlayer.Character
	if not char then return end
	local now = os.clock()
	if now >= Noclip.nextRefresh then
		Noclip.parts = {}
		for _, d in ipairs(char:GetDescendants()) do
			if d:IsA("BasePart") then Noclip.parts[#Noclip.parts + 1] = d end
		end
		Noclip.nextRefresh = now + 1
	end
	for _, part in ipairs(Noclip.parts) do
		if part.Parent and part.CanCollide then
			Noclip.orig[part] = true
			part.CanCollide = false
		end
	end
end

function F.restoreNoclip()
	for part in pairs(Noclip.orig) do
		if part.Parent then part.CanCollide = true end
	end
	Noclip.orig = {}
	Noclip.parts = {}
	Noclip.nextRefresh = 0
end

function F.stopFly()
	pcall(function() if Fly.bv then Fly.bv:Destroy() end end)
	pcall(function() if Fly.bg then Fly.bg:Destroy() end end)
	pcall(function() if Fly.hum and Fly.hum.Parent then Fly.hum.PlatformStand = false end end)
	Fly.bv, Fly.bg, Fly.hum = nil, nil, nil
	State.FlyVertical = 0
end

function F.startFly()
	F.stopFly()
	local hum, hrp = U.getHum(LocalPlayer), U.getHRP(LocalPlayer)
	if not hum or not hrp then return end
	Fly.hum = hum
	Fly.bv = new("BodyVelocity", { MaxForce = Vector3.new(9e9, 9e9, 9e9), Velocity = Vector3.zero, Parent = hrp })
	Fly.bg = new("BodyGyro", { MaxTorque = Vector3.new(9e9, 9e9, 9e9), P = 9000, CFrame = hrp.CFrame, Parent = hrp })
	hum.PlatformStand = true
end

function F.flyStep()
	if not Settings.Fly then return end
	local hum, hrp = U.getHum(LocalPlayer), U.getHRP(LocalPlayer)
	local cam = Workspace.CurrentCamera
	if not hum or not hrp or not cam or hum.Health <= 0 then return end
	if not Fly.bv or not Fly.bv.Parent then F.startFly() end
	if not Fly.bv then return end
	local cf = cam.CFrame
	local vel = Vector3.zero
	local md = hum.MoveDirection
	if md.Magnitude > 0.05 then
		local rel = cf:VectorToObjectSpace(md)
		vel = cf.LookVector * (-rel.Z) + cf.RightVector * rel.X
	end
	vel = vel + Vector3.new(0, State.FlyVertical, 0)
	if vel.Magnitude > 1 then vel = vel.Unit end
	Fly.bv.Velocity = vel * Settings.FlySpeed
	local flat = Vector3.new(cf.LookVector.X, 0, cf.LookVector.Z)
	if flat.Magnitude > 0.01 then Fly.bg.CFrame = CFrame.lookAt(Vector3.zero, flat) end
end

function F.clickTeleport(screenPos)
	if not Settings.ClickTp then return end
	local cam = Workspace.CurrentCamera
	local char = LocalPlayer.Character
	if not cam or not char then return end
	local ray = cam:ViewportPointToRay(screenPos.X, screenPos.Y)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { char }
	local hit = Workspace:Raycast(ray.Origin, ray.Direction * 2000, params)
	if hit then
		U.teleportTo(CFrame.new(hit.Position + Vector3.new(0, 3, 0)))
	end
end

function F.onCharacterAdded(char)
	task.spawn(function()
		local hum = char:WaitForChild("Humanoid", 10)
		local hrp = char:WaitForChild("HumanoidRootPart", 10)
		if not (hum and hrp) or not State.Running then return end
		U.safe("respawn", function()
			F.restoreNoclip()
			Fly.bv, Fly.bg, Fly.hum = nil, nil, nil
			if Settings.Fly then F.startFly() end
			F.applyMovementStats()
			Collector.target = nil
			State.GrabbingGun = false
		end)
	end)
end

----------------------------------------------------------------------
-- Combat helpers
----------------------------------------------------------------------
local LastStab = 0
local AimLos = { t = 0, ok = false, target = nil }

function F.reachStep()
	if not Settings.Reach or State.Roles[LocalPlayer] ~= "Murderer" then return end
	local char = LocalPlayer.Character
	local hum, hrp = U.getHum(LocalPlayer), U.getHRP(LocalPlayer)
	if not char or not hum or not hrp or hum.Health <= 0 then return end
	local best, bestDist = nil, Settings.ReachRange
	for _, p in ipairs(Players:GetPlayers()) do
		if p ~= LocalPlayer and U.isAlive(p) and not p.Character:FindFirstChildOfClass("ForceField") then
			local d = (U.getHRP(p).Position - hrp.Position).Magnitude
			if d <= bestDist then best, bestDist = p, d end
		end
	end
	if not best then return end
	local knife = char:FindFirstChild(CONFIG.KnifeToolName)
	if not (knife and knife:IsA("Tool")) then
		local bp = LocalPlayer:FindFirstChildOfClass("Backpack")
		local bk = bp and bp:FindFirstChild(CONFIG.KnifeToolName)
		if bk and bk:IsA("Tool") then
			hum:EquipTool(bk)
			task.wait(0.15)
			knife = char:FindFirstChild(CONFIG.KnifeToolName)
		end
		if not (knife and knife:IsA("Tool")) then return end
	end
	if os.clock() - LastStab < Settings.StabInterval then return end
	LastStab = os.clock()
	if not U.isAlive(best) then return end
	knife:Activate()
	if Caps.firetouchinterest then
		local handle = knife:FindFirstChild("Handle") or knife:FindFirstChildWhichIsA("BasePart", true)
		local tp = U.getHRP(best)
		if handle and tp then
			pcall(Caps.firetouchinterest, handle, tp, 0)
			task.wait()
			pcall(Caps.firetouchinterest, handle, tp, 1)
		end
	elseif not State.WarnedNoFti then
		State.WarnedNoFti = true
		Notify("firetouchinterest missing: reach limited to native knife range", "warn")
	end
end

function F.pickAimPart(char)
	for _, n in ipairs(CONFIG.AimPartNames) do
		local p = char:FindFirstChild(n)
		if p and p:IsA("BasePart") then return p end
	end
	return nil
end

function F.aimStep(dt, cam)
	if not Settings.AimOn then return end
	local myChar = LocalPlayer.Character
	if not myChar then return end
	local gun = myChar:FindFirstChild(CONFIG.GunToolName)
	if not (gun and gun:IsA("Tool")) then return end
	local mur = State.Murderer
	if not mur or mur == LocalPlayer or not U.isAlive(mur) then return end
	local tChar = mur.Character
	local part = F.pickAimPart(tChar)
	if not part then return end
	local camCF = cam.CFrame
	local dir = part.Position - camCF.Position
	if dir.Magnitude < 1 then return end
	local angle = math.deg(math.acos(U.clamp(camCF.LookVector:Dot(dir.Unit), -1, 1)))
	if angle > Settings.AimFov then return end
	local now = os.clock()
	if AimLos.target ~= mur or now - AimLos.t > CONFIG.AimLosInterval then
		local params = RaycastParams.new()
		params.FilterType = Enum.RaycastFilterType.Exclude
		params.FilterDescendantsInstances = { myChar }
		local res = Workspace:Raycast(camCF.Position, dir, params)
		AimLos.ok = (res == nil) or res.Instance:IsDescendantOf(tChar)
		AimLos.t, AimLos.target = now, mur
	end
	if not AimLos.ok then return end
	local alpha = 1 - (1 - U.clamp(Settings.AimStrength, 0.01, 1)) ^ (dt * 60)
	cam.CFrame = camCF:Lerp(CFrame.lookAt(camCF.Position, part.Position), alpha)
end

----------------------------------------------------------------------
-- v2: Murderer hitbox enlarge (client-side; server may or may not use it)
----------------------------------------------------------------------
function F.restoreHitbox()
	local o = State.HitboxOrig
	if o and o.part and o.part.Parent then
		pcall(function()
			o.part.Size = o.size
			o.part.CanCollide = o.canCollide
			o.part.Transparency = o.transparency
		end)
	end
	State.HitboxOrig = nil
	State.HitboxTargetPlayer = nil
end

function F.applyHitboxTo(player)
	local char = player.Character
	local part = char and char:FindFirstChild(Settings.AimPartChoice)
	if not (part and part:IsA("BasePart")) then return end
	if State.HitboxOrig and State.HitboxOrig.part == part then return end
	F.restoreHitbox()
	State.HitboxOrig = {
		part = part, size = part.Size, canCollide = part.CanCollide, transparency = part.Transparency,
	}
	State.HitboxTargetPlayer = player
	local scale = U.clamp(Settings.HitboxSize, CONFIG.HitboxMin, CONFIG.HitboxMax)
	part.Size = U.hitboxScaledSize(State.HitboxOrig.size, scale)
	part.CanCollide = false
	part.Transparency = math.max(part.Transparency, 0.92)
end

function U.hitboxScaledSize(orig, scale)
	return Vector3.new(orig.X * scale, orig.Y * scale, orig.Z * scale)
end

function F.hitboxStep()
	local scale = Settings.HitboxSize
	local mur = State.Murderer
	if not State.RoundActive or scale <= 1.001 or not mur or mur == LocalPlayer or not U.isAlive(mur) then
		if State.HitboxOrig then F.restoreHitbox() end
		return
	end
	if State.HitboxTargetPlayer ~= mur then
		F.applyHitboxTo(mur)
	else
		local o = State.HitboxOrig
		if o and o.part and o.part.Parent then
			local want = U.hitboxScaledSize(o.size, U.clamp(scale, CONFIG.HitboxMin, CONFIG.HitboxMax))
			if (o.part.Size - want).Magnitude > 0.05 then o.part.Size = want end
		end
	end
end

----------------------------------------------------------------------
-- v2: Auto Bullet (Sheriff/gun holder) with target prediction
----------------------------------------------------------------------
local VelEst = setmetatable({}, { __mode = "k" }) -- player -> smoothed velocity Vector3

function F.smoothedVelocity(player, hrp)
	local raw = hrp.AssemblyLinearVelocity
	if not (U.isFinite(raw.X) and U.isFinite(raw.Y) and U.isFinite(raw.Z)) then raw = Vector3.zero end
	local prev = VelEst[player] or raw
	local smoothed = prev:Lerp(raw, 0.35)
	VelEst[player] = smoothed
	return smoothed
end

function U.isFinite(n)
	return n == n and n ~= math.huge and n ~= -math.huge
end

function F.predictedAimPoint(target, hrp, part, pingSeconds)
	local vel = F.smoothedVelocity(target, hrp)
	local leadTime = U.clamp(pingSeconds + Settings.PredictStrength, 0, CONFIG.ShootPredictionMax)
	local point = part.Position + vel * leadTime
	if Settings.GravityComp then
		point = point + Vector3.new(0, Settings.GravityCompAmount, 0)
	end
	return point
end

function F.wallClear(origin, point, ignore)
	if not Settings.WallCheck then return true end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { ignore }
	local dir = point - origin
	if dir.Magnitude < 0.5 then return true end
	local hit = Workspace:Raycast(origin, dir, params)
	return hit == nil or (hit.Position - point).Magnitude < 3
end

function F.pingSeconds()
	local ok, stats = pcall(function() return game:GetService("Stats") end)
	if ok and stats then
		local okN, net = pcall(function() return stats.Network end)
		if okN and net then
			local okP, item = pcall(function() return net.ServerStatsItem["Data Ping"] end)
			if okP and item then
				local okV, v = pcall(function() return item:GetValue() end)
				if okV and type(v) == "number" then return v / 1000 end
			end
		end
	end
	return 0.08 -- unmeasured fallback; labeled as an estimate in the UI
end

function F.doShoot()
	local now = os.clock()
	if now - State.LastShoot < CONFIG.ShootCooldown then return end
	local myChar = LocalPlayer.Character
	local hum = U.getHum(LocalPlayer)
	if not myChar or not hum or hum.Health <= 0 then Notify("Not alive, can't shoot", "warn") return end
	local gun = myChar:FindFirstChild(CONFIG.GunToolName)
	if not (gun and gun:IsA("Tool")) then
		local bp = LocalPlayer:FindFirstChildOfClass("Backpack")
		local g = bp and bp:FindFirstChild(CONFIG.GunToolName)
		if g and g:IsA("Tool") then
			hum:EquipTool(g)
			task.wait(0.1)
			gun = myChar:FindFirstChild(CONFIG.GunToolName)
		end
	end
	if not (gun and gun:IsA("Tool")) then Notify("Gun not held or in Backpack", "warn") return end
	local mur = State.Murderer
	if not mur or mur == LocalPlayer or not U.isAlive(mur) then Notify("No valid murderer target", "warn") return end
	local part = F.pickAimPart(mur.Character) or U.getHRP(mur)
	local hrp = U.getHRP(mur)
	local myHrp = U.getHRP(LocalPlayer)
	if not part or not hrp or not myHrp then Notify("Target has no usable part yet", "warn") return end
	local point = F.predictedAimPoint(mur, hrp, part, F.pingSeconds())
	if not F.wallClear(myHrp.Position, point, myChar) then
		Notify("Target not clear (wall check)", "warn")
		return
	end
	if not State.GunMechanism then F.detectMechanism(CONFIG.GunToolName, CONFIG.GunRemoteNamePatterns, "GunMechanism", "GunMechanism") end
	local mech = State.GunMechanism
	if not mech then Notify("No gun fire mechanism detected", "err") return end
	State.LastShoot = now
	local fired = F.fireMechanism(mech, gun, point)
	if fired then
		local via = (mech.kind == "remote") and (mech.class .. " " .. mech.name) or "Activate() fallback"
		Notify("Shot fired via " .. via, mech.kind == "remote" and "ok" or "warn")
	else
		Notify("Shoot failed (mechanism did not fire)", "err")
	end
end

----------------------------------------------------------------------
-- v2: Kill All / Kill Selected (Murderer, reuses the real knife touch
-- mechanism already used by the Reach helper: Activate() + firetouchinterest)
----------------------------------------------------------------------
function F.knifeEquip()
	local char = LocalPlayer.Character
	if not char then return nil end
	local knife = char:FindFirstChild(CONFIG.KnifeToolName)
	if knife and knife:IsA("Tool") then return knife end
	local bp = LocalPlayer:FindFirstChildOfClass("Backpack")
	local bk = bp and bp:FindFirstChild(CONFIG.KnifeToolName)
	local hum = U.getHum(LocalPlayer)
	if bk and bk:IsA("Tool") and hum then
		hum:EquipTool(bk)
		task.wait(0.15)
		knife = char:FindFirstChild(CONFIG.KnifeToolName)
	end
	return (knife and knife:IsA("Tool")) and knife or nil
end

function F.strikeOnce(target)
	local knife = F.knifeEquip()
	local hrp = U.getHRP(LocalPlayer)
	local tHrp = U.getHRP(target)
	if not knife or not hrp or not tHrp or not U.isAlive(target) then return false end
	knife:Activate()
	if Caps.firetouchinterest then
		local handle = knife:FindFirstChild("Handle") or knife:FindFirstChildWhichIsA("BasePart", true)
		if handle then
			pcall(Caps.firetouchinterest, handle, tHrp, 0)
			task.wait()
			pcall(Caps.firetouchinterest, handle, tHrp, 1)
		end
	end
	return true
end

function F.approachAndStrike(target, token, isKillAllToken)
	local deadline = os.clock() + CONFIG.KillPerTargetTimeout
	while State.Running and os.clock() < deadline do
		if isKillAllToken and State.KillAllToken ~= token then return "stopped" end
		if not isKillAllToken and State.KillSelectedToken ~= token then return "stopped" end
		if not State.RoundActive or State.Roles[LocalPlayer] ~= "Murderer" then return "not-murderer" end
		if not target or target.Parent ~= Players or not U.isAlive(target) then return "invalid" end
		local hrp, tHrp = U.getHRP(LocalPlayer), U.getHRP(target)
		if not hrp or not tHrp then return "invalid" end
		local delta = tHrp.Position - hrp.Position
		local dist = delta.Magnitude
		if dist > CONFIG.KillApproachRange then
			local step = math.min(dist - CONFIG.KillApproachRange + 1, CONFIG.KillApproachSpeed * 0.05)
			hrp.CFrame = CFrame.new(hrp.Position + delta.Unit * step) * (hrp.CFrame - hrp.CFrame.Position)
			hrp.AssemblyLinearVelocity = Vector3.zero
		else
			if os.clock() - LastStab >= Settings.StabInterval then
				LastStab = os.clock()
				F.strikeOnce(target)
			end
		end
		task.wait(0.05)
		if not U.isAlive(target) then return "killed" end
	end
	return "timeout"
end

function F.killAllLoop()
	State.KillAllToken = (State.KillAllToken or 0) + 1
	local token = State.KillAllToken
	State.KillAllActive = true
	State.KillAllCount = 0
	task.spawn(function()
		U.safe("killAll", function()
			while State.Running and Settings.KillAllOn and State.KillAllToken == token do
				if not State.RoundActive or State.Roles[LocalPlayer] ~= "Murderer" then
					State.KillAllCurrent = nil
					task.wait(0.3)
				else
					local best, bestD = nil, nil
					local hrp = U.getHRP(LocalPlayer)
					if hrp then
						for _, p in ipairs(Players:GetPlayers()) do
							if p ~= LocalPlayer and U.isAlive(p) then
								local d = (U.getHRP(p).Position - hrp.Position).Magnitude
								if not bestD or d < bestD then best, bestD = p, d end
							end
						end
					end
					if not best then
						State.KillAllCurrent = nil
						task.wait(0.3)
					else
						State.KillAllCurrent = best
						local result = F.approachAndStrike(best, token, true)
						if result == "killed" then State.KillAllCount = State.KillAllCount + 1 end
						if result == "stopped" or result == "not-murderer" then break end
						task.wait(Settings.KillAllDelay)
					end
				end
			end
			State.KillAllActive = false
			State.KillAllCurrent = nil
		end)
	end)
end

function F.killSelectedOnce()
	local name = State.SelectedPlayer2
	local target = name and Players:FindFirstChild(name)
	if not target then Notify("Select a valid player first", "warn") return end
	if State.Roles[LocalPlayer] ~= "Murderer" then Notify("You are not the Murderer", "warn") return end
	State.KillSelectedToken = (State.KillSelectedToken or 0) + 1
	local token = State.KillSelectedToken
	State.KillSelectedActive = true
	task.spawn(function()
		U.safe("killSelected", function()
			repeat
				local result = F.approachAndStrike(target, token, false)
			until result == "killed" or result == "invalid" or result == "stopped" or result == "not-murderer"
				or not Settings.KillSelectedChase
			State.KillSelectedActive = false
		end)
	end)
end

----------------------------------------------------------------------
-- v2: Auto Grab Gun (watches for the Sheriff's dropped gun automatically)
----------------------------------------------------------------------
function F.autoGrabCheck()
	if not Settings.AutoGrabGunOn then return end
	if not State.RoundActive then return end
	if os.clock() - State.LastAutoGrab < CONFIG.AutoGrabCooldownSeconds then return end
	if State.Roles[LocalPlayer] == "Murderer" then return end
	if not U.isAlive(LocalPlayer) then return end
	local drop = State.GunDrop
	if not (drop and drop.Parent) then return end
	if U.hasTool(LocalPlayer, CONFIG.GunToolName) then return end
	State.LastAutoGrab = os.clock()
	F.grabGun()
end

----------------------------------------------------------------------
-- Visual / utility features
----------------------------------------------------------------------
local FullbrightOrig, FogOrig = nil, nil
local CameraFovOrig = nil
local Fps = { records = {}, token = 0, active = false, quality = nil }

function F.applyLighting()
	if Settings.Fullbright then
		if not FullbrightOrig then
			FullbrightOrig = {
				Brightness = Lighting.Brightness, ClockTime = Lighting.ClockTime,
				GlobalShadows = Lighting.GlobalShadows, Ambient = Lighting.Ambient,
				OutdoorAmbient = Lighting.OutdoorAmbient,
			}
		end
		Lighting.Brightness = 2
		Lighting.ClockTime = 14
		Lighting.GlobalShadows = false
		Lighting.Ambient = Color3.fromRGB(178, 178, 178)
		Lighting.OutdoorAmbient = Color3.fromRGB(178, 178, 178)
	elseif FullbrightOrig then
		for k, v in pairs(FullbrightOrig) do pcall(function() Lighting[k] = v end) end
		FullbrightOrig = nil
	end
	if Settings.NoFog then
		if not FogOrig then
			FogOrig = { FogEnd = Lighting.FogEnd, FogStart = Lighting.FogStart, atmo = {} }
			for _, c in ipairs(Lighting:GetChildren()) do
				if c:IsA("Atmosphere") then FogOrig.atmo[c] = { Density = c.Density, Haze = c.Haze } end
			end
		end
		Lighting.FogEnd = 1e6
		Lighting.FogStart = 1e6
		for c in pairs(FogOrig.atmo) do
			if c.Parent then c.Density = 0 c.Haze = 0 end
		end
	elseif FogOrig then
		Lighting.FogEnd = FogOrig.FogEnd
		Lighting.FogStart = FogOrig.FogStart
		for c, v in pairs(FogOrig.atmo) do
			if c.Parent then c.Density = v.Density c.Haze = v.Haze end
		end
		FogOrig = nil
	end
end

function F.restoreLighting()
	local fb, nf = Settings.Fullbright, Settings.NoFog
	Settings.Fullbright, Settings.NoFog = false, false
	F.applyLighting()
	Settings.Fullbright, Settings.NoFog = fb, nf
end

function F.applyFov(cam)
	if Settings.FovOn then
		if not CameraFovOrig then CameraFovOrig = cam.FieldOfView end
		if cam.FieldOfView ~= Settings.Fov then cam.FieldOfView = Settings.Fov end
	elseif CameraFovOrig then
		cam.FieldOfView = CameraFovOrig
		CameraFovOrig = nil
	end
end

function F.fpsRecord(inst, prop, old)
	Fps.records[#Fps.records + 1] = { inst, prop, old }
end

function F.fpsEnable()
	Fps.token = Fps.token + 1
	local token = Fps.token
	Fps.active = true
	task.spawn(function()
		U.safe("fpsBoost", function()
			pcall(function()
				local r = settings().Rendering
				if not Fps.quality then Fps.quality = r.QualityLevel end
				r.QualityLevel = Enum.QualityLevel.Level01
			end)
			if Lighting.GlobalShadows then F.fpsRecord(Lighting, "GlobalShadows", true) Lighting.GlobalShadows = false end
			for _, c in ipairs(Lighting:GetChildren()) do
				if c:IsA("BloomEffect") or c:IsA("BlurEffect") or c:IsA("SunRaysEffect") or c:IsA("DepthOfFieldEffect") then
					if c.Enabled then F.fpsRecord(c, "Enabled", true) c.Enabled = false end
				end
			end
			local n = 0
			for _, d in ipairs(Workspace:GetDescendants()) do
				if token ~= Fps.token or not State.Running then return end
				if d:IsA("ParticleEmitter") or d:IsA("Trail") or d:IsA("Smoke") or d:IsA("Fire") or d:IsA("Sparkles") or d:IsA("Beam") then
					if d.Enabled then F.fpsRecord(d, "Enabled", true) d.Enabled = false end
				elseif d:IsA("BasePart") then
					if d.CastShadow then F.fpsRecord(d, "CastShadow", true) d.CastShadow = false end
					if d.Material ~= Enum.Material.SmoothPlastic then F.fpsRecord(d, "Material", d.Material) d.Material = Enum.Material.SmoothPlastic end
					if d.Reflectance > 0 then F.fpsRecord(d, "Reflectance", d.Reflectance) d.Reflectance = 0 end
				end
				n = n + 1
				if n % 1500 == 0 then task.wait() end
			end
		end)
	end)
end

function F.fpsDisable()
	Fps.token = Fps.token + 1
	Fps.active = false
	local recs = Fps.records
	Fps.records = {}
	for i, r in ipairs(recs) do
		local inst = r[1]
		if inst and inst.Parent then pcall(function() inst[r[2]] = r[3] end) end
		if i % 2000 == 0 then task.wait() end
	end
	pcall(function()
		if Fps.quality then settings().Rendering.QualityLevel = Fps.quality end
	end)
	Fps.quality = nil
end

function F.applyFpsBoost()
	if Settings.FpsBoost and not Fps.active then
		F.fpsEnable()
	elseif not Settings.FpsBoost and Fps.active then
		task.spawn(function() U.safe("fpsRestore", F.fpsDisable) end)
	end
end

function F.spectate(player)
	State.SpectateTarget = player
	if not player then
		local cam = Workspace.CurrentCamera
		local hum = U.getHum(LocalPlayer)
		if cam and hum then cam.CameraSubject = hum end
	end
end

function F.spectateStep()
	local target = State.SpectateTarget
	local cam = Workspace.CurrentCamera
	if not target or not cam then return end
	if target.Parent ~= Players then
		F.spectate(nil)
		Notify("Spectated player left", "info")
		return
	end
	local hum = U.getHum(target)
	if hum and cam.CameraSubject ~= hum then cam.CameraSubject = hum end
end

function F.rejoin()
	Notify("Rejoining...", "info")
	local ok = pcall(function()
		if #Players:GetPlayers() <= 1 then
			TeleportService:Teleport(game.PlaceId, LocalPlayer)
		else
			TeleportService:TeleportToPlaceInstance(game.PlaceId, game.JobId, LocalPlayer)
		end
	end)
	if not ok then Notify("Rejoin failed", "err") end
end

function F.serverHop()
	if not Caps.request then
		Notify("request() missing: teleporting to a fresh server instead", "warn")
		pcall(function() TeleportService:Teleport(game.PlaceId, LocalPlayer) end)
		return
	end
	Notify("Searching servers...", "info")
	task.spawn(function()
		U.safe("serverHop", function()
			local all, good, cursor = {}, {}, nil
			for _ = 1, CONFIG.ServerHopMaxPages do
				local url = "https://games.roblox.com/v1/games/" .. tostring(game.PlaceId) .. "/servers/Public?sortOrder=Desc&limit=100"
				if cursor then url = url .. "&cursor=" .. cursor end
				local ok, res = pcall(Caps.request, { Url = url, Method = "GET" })
				if not ok or type(res) ~= "table" or type(res.Body) ~= "string" then break end
				if res.StatusCode == 429 then Notify("Rate limited by Roblox, try later", "warn") break end
				local okj, data = pcall(HttpService.JSONDecode, HttpService, res.Body)
				if not okj or type(data) ~= "table" or type(data.data) ~= "table" then break end
				for _, s in ipairs(data.data) do
					if type(s) == "table" and s.id ~= game.JobId and type(s.playing) == "number" and type(s.maxPlayers) == "number"
						and s.playing < s.maxPlayers - 1 then
						all[#all + 1] = s.id
						if s.playing >= CONFIG.ServerHopMinPlayers then good[#good + 1] = s.id end
					end
				end
				if #good >= 5 then break end
				cursor = data.nextPageCursor
				if not cursor then break end
			end
			local pool = (#good > 0) and good or all
			if #pool == 0 then Notify("No suitable server found", "warn") return end
			local id = pool[math.random(1, #pool)]
			Notify("Hopping...", "ok")
			TeleportService:TeleportToPlaceInstance(game.PlaceId, id, LocalPlayer)
		end)
	end)
end

function F.copyJobId()
	if Caps.setclipboard then
		local ok = pcall(Caps.setclipboard, game.JobId)
		Notify(ok and "JobId copied" or "Copy failed", ok and "ok" or "err")
	else
		Notify("setclipboard missing: JobId is shown in Misc", "warn")
	end
end

----------------------------------------------------------------------
-- Teleport helpers
----------------------------------------------------------------------
function F.findSpawnPosition(root)
	if not root then return nil end
	local spots = {}
	for _, d in ipairs(root:GetDescendants()) do
		if d:IsA("SpawnLocation") then
			spots[#spots + 1] = d
		elseif d:IsA("BasePart") and d.Parent and d.Parent.Name == CONFIG.MapSpawnsFolderName then
			spots[#spots + 1] = d
		end
	end
	if #spots == 0 then return nil end
	local s = spots[math.random(1, #spots)]
	return s.Position + Vector3.new(0, 4, 0)
end

function F.findMapModel()
	for _, child in ipairs(Workspace:GetChildren()) do
		if child:IsA("Model") and child.Name ~= CONFIG.LobbyModelName and not Players:GetPlayerFromCharacter(child) then
			if child:FindFirstChild(CONFIG.CoinContainerName) or child:FindFirstChild(CONFIG.MapSpawnsFolderName, true) then
				return child
			end
		end
	end
	local c = State.CoinContainer
	while c and c.Parent and c.Parent ~= Workspace do c = c.Parent end
	if c and c.Parent == Workspace then return c end
	return nil
end

function F.teleportLobby()
	local pos = F.findSpawnPosition(Workspace:FindFirstChild(CONFIG.LobbyModelName))
	if not pos then
		for _, d in ipairs(Workspace:GetDescendants()) do
			if d:IsA("SpawnLocation") then pos = d.Position + Vector3.new(0, 4, 0) break end
		end
	end
	if pos and U.teleportTo(CFrame.new(pos)) then Notify("Teleported to lobby", "ok")
	else Notify("Lobby spawn not found (check CONFIG.LobbyModelName)", "warn") end
end

function F.teleportMap()
	local map = F.findMapModel()
	local pos = map and F.findSpawnPosition(map)
	if pos and U.teleportTo(CFrame.new(pos)) then Notify("Teleported to map spawn", "ok")
	else Notify("Map spawn not found (no round running?)", "warn") end
end

function F.teleportToSelected()
	local p = State.SelectedPlayer and Players:FindFirstChild(State.SelectedPlayer)
	local hrp = p and U.getHRP(p)
	if not hrp then Notify("Select a valid player first", "warn") return end
	if U.teleportTo(hrp.CFrame * CFrame.new(0, 0, 3)) then Notify("Teleported to " .. U.name(p), "ok") end
end

----------------------------------------------------------------------
-- Config save / load
----------------------------------------------------------------------
function F.collectConfig()
	local data = {}
	for key, entry in pairs(Registry) do data[key] = entry.get() end
	return data
end

function F.saveConfig()
	local data = F.collectConfig()
	local okEnc, json = pcall(HttpService.JSONEncode, HttpService, { version = 1, values = data })
	if not okEnc then Notify("Config encode failed", "err") return end
	local mem = HttpService:JSONDecode(json)
	State.Memory = mem
	if type(env[FLAG]) == "table" then env[FLAG].Memory = mem end
	if Caps.writefile then
		local ok = pcall(function()
			if Caps.makefolder and (not Caps.isfolder or not Caps.isfolder(CONFIG.SaveFolder)) then
				Caps.makefolder(CONFIG.SaveFolder)
			end
			Caps.writefile(CONFIG.SaveFile, json)
		end)
		Notify(ok and "Config saved to file" or "File write failed, kept in memory", ok and "ok" or "warn")
	else
		Notify("writefile missing: config kept in memory only", "warn")
	end
end

function F.applyConfigTable(t)
	if type(t) ~= "table" or type(t.values) ~= "table" then return 0 end
	local n = 0
	for key, val in pairs(t.values) do
		local entry = Registry[key]
		if entry then
			local ok = pcall(entry.set, val)
			if ok then n = n + 1 end
		end
	end
	return n
end

function F.loadConfig(silent)
	local loaded = false
	if Caps.readfile and Caps.isfile then
		local okF, exists = pcall(Caps.isfile, CONFIG.SaveFile)
		if okF and exists then
			local okR, raw = pcall(Caps.readfile, CONFIG.SaveFile)
			if okR and type(raw) == "string" then
				local okD, t = pcall(HttpService.JSONDecode, HttpService, raw)
				if okD then
					local n = F.applyConfigTable(t)
					loaded = true
					if not silent then Notify("Config loaded (" .. n .. " values)", "ok") end
				end
			end
		end
	end
	if not loaded and State.Memory then
		local n = F.applyConfigTable(State.Memory)
		loaded = n > 0
		if loaded and not silent then Notify("Config loaded from memory", "ok") end
	end
	if not loaded and not silent then Notify("No saved config found", "warn") end
end

function F.resetDefaults()
	for key, def in pairs(Defaults) do
		local entry = Registry[key]
		if entry then pcall(entry.set, def) end
	end
	Notify("Defaults restored", "ok")
end

----------------------------------------------------------------------
-- UI: theme helpers
----------------------------------------------------------------------
function UI.onAccent(fn)
	AccentCallbacks[#AccentCallbacks + 1] = fn
end

function UI.bindAccent(inst, prop)
	AccentBinds[#AccentBinds + 1] = { inst, prop }
	inst[prop] = Theme.Accent
end

function UI.setAccent(c)
	Theme.Accent = c
	for _, b in ipairs(AccentBinds) do
		if b[1].Parent then pcall(function() b[1][b[2]] = c end) end
	end
	for _, fn in ipairs(AccentCallbacks) do pcall(fn, c) end
end

function UI.corner(r) return new("UICorner", { CornerRadius = UDim.new(0, r or 8) }) end

function UI.mkText(props)
	local p = {
		BackgroundTransparency = 1, Font = Enum.Font.GothamMedium, TextSize = 14,
		TextColor3 = Theme.Text, TextXAlignment = Enum.TextXAlignment.Left,
	}
	for k, v in pairs(props) do p[k] = v end
	return new("TextLabel", p)
end

local OrderCounters = setmetatable({}, { __mode = "k" })
function UI.nextOrder(parent)
	local n = (OrderCounters[parent] or 0) + 1
	OrderCounters[parent] = n
	return n
end

UI.FitScale = 1
function UI.currentScale() return UI.FitScale * Settings.UiScale end

function UI.recalcScale()
	local cam = Workspace.CurrentCamera
	if not cam or not UI.WindowScale then return end
	local vp = cam.ViewportSize
	local fit = math.min(vp.X * 0.94 / CONFIG.WindowW, vp.Y * 0.90 / CONFIG.WindowH, 1.25)
	UI.FitScale = U.clamp(fit, 0.5, 1.25)
	local s = UI.currentScale()
	if State.WindowOpen and math.abs(UI.WindowScale.Scale - s) > 0.004 and not UI.Animating then UI.WindowScale.Scale = s end
	if UI.ToastScale then UI.ToastScale.Scale = U.clamp(UI.FitScale, 0.75, 1.1) end
end

function UI.ripple(button, input)
	local s = UI.currentScale()
	local rel = (Vector2.new(input.Position.X, input.Position.Y) - button.AbsolutePosition) / s
	local size = math.max(button.AbsoluteSize.X, button.AbsoluteSize.Y) / s * 2
	local r = new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromOffset(rel.X, rel.Y),
		Size = UDim2.fromOffset(0, 0), BackgroundColor3 = Color3.new(1, 1, 1),
		BackgroundTransparency = 0.8, BorderSizePixel = 0, Parent = button,
	}, { new("UICorner", { CornerRadius = UDim.new(1, 0) }) })
	tween(r, { Size = UDim2.fromOffset(size, size), BackgroundTransparency = 1 }, 0.45)
	task.delay(0.5, function() pcall(function() r:Destroy() end) end)
end

function UI.clampOnScreen(obj)
	local cam = Workspace.CurrentCamera
	if not cam then return end
	local vp = cam.ViewportSize
	local pos, size = obj.AbsolutePosition, obj.AbsoluteSize
	local dx, dy = 0, 0
	if pos.X + size.X < 80 then dx = 80 - (pos.X + size.X) elseif pos.X > vp.X - 80 then dx = (vp.X - 80) - pos.X end
	if pos.Y + size.Y < 60 then dy = 60 - (pos.Y + size.Y) elseif pos.Y > vp.Y - 60 then dy = (vp.Y - 60) - pos.Y end
	if dx ~= 0 or dy ~= 0 then
		local p = obj.Position
		obj.Position = UDim2.new(p.X.Scale, p.X.Offset + dx, p.Y.Scale, p.Y.Offset + dy)
	end
end

-- Strict, fully-on-screen clamp for small round buttons (Z / SHOOT): the whole
-- object stays inside the viewport, respecting the GuiInset/safe-area at top.
function UI.clampStrict(obj)
	local cam = Workspace.CurrentCamera
	if not cam then return end
	local vp = cam.ViewportSize
	local padTop = 0
	pcall(function() padTop = GuiService:GetGuiInset().Y end)
	local pos, size = obj.AbsolutePosition, obj.AbsoluteSize
	local minX, maxX = 0, math.max(vp.X - size.X, 0)
	local minY, maxY = padTop, math.max(vp.Y - size.Y - padTop, padTop)
	local dx, dy = 0, 0
	if pos.X < minX then dx = minX - pos.X elseif pos.X > maxX then dx = maxX - pos.X end
	if pos.Y < minY then dy = minY - pos.Y elseif pos.Y > maxY then dy = maxY - pos.Y end
	if dx ~= 0 or dy ~= 0 then
		local p = obj.Position
		obj.Position = UDim2.new(p.X.Scale, p.X.Offset + dx, p.Y.Scale, p.Y.Offset + dy)
	end
	return dx ~= 0 or dy ~= 0
end

-- Snaps a strictly-clamped round button to the nearer horizontal screen edge.
function UI.snapToEdge(obj)
	local cam = Workspace.CurrentCamera
	if not cam then return end
	local vp = cam.ViewportSize
	local pos, size = obj.AbsolutePosition, obj.AbsoluteSize
	local center = pos.X + size.X / 2
	local targetX = (center < vp.X / 2) and 10 or math.max(vp.X - size.X - 10, 10)
	local p = obj.Position
	tween(obj, { Position = UDim2.new(0, targetX, p.Y.Scale, p.Y.Offset) }, 0.18, Enum.EasingStyle.Quad)
end

function UI.makeDraggable(handle, target, onTap, opts)
	opts = opts or {}
	local clampFn = opts.strict and UI.clampStrict or UI.clampOnScreen
	local dragging, dragInput, startPos, startUDim, moved = false, nil, nil, nil, false
	U.connect("drag", handle.InputBegan, function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			dragging, moved, dragInput = true, false, input
			startPos, startUDim = input.Position, target.Position
		end
	end)
	U.connect("drag", UserInputService.InputChanged, function(input)
		if not dragging then return end
		if input == dragInput or input.UserInputType == Enum.UserInputType.MouseMovement then
			local d = input.Position - startPos
			if d.Magnitude > 6 then moved = true end
			if moved then
				target.Position = UDim2.new(startUDim.X.Scale, startUDim.X.Offset + d.X, startUDim.Y.Scale, startUDim.Y.Offset + d.Y)
				if opts.continuousClamp then clampFn(target) end
			end
		end
	end)
	U.connect("drag", UserInputService.InputEnded, function(input)
		if dragging and (input == dragInput or input.UserInputType == Enum.UserInputType.MouseButton1) then
			dragging = false
			if moved then
				clampFn(target)
				if opts.snapEdge then UI.snapToEdge(target) end
				if opts.onDragEnd then U.safe("dragEnd", opts.onDragEnd, target) end
			elseif onTap then
				onTap()
			end
		end
	end)
end

----------------------------------------------------------------------
-- UI: components
----------------------------------------------------------------------
function UI.Section(parent, text)
	local holder = new("Frame", {
		Size = UDim2.new(1, 0, 0, 26), BackgroundTransparency = 1, LayoutOrder = UI.nextOrder(parent), Parent = parent,
	})
	local l = UI.mkText({
		Size = UDim2.new(1, 0, 0, 18), Text = string.upper(text), Font = Enum.Font.GothamBold,
		TextSize = 12, Parent = holder,
	})
	UI.bindAccent(l, "TextColor3")
	local underline = new("Frame", {
		Position = UDim2.new(0, 0, 0, 20), Size = UDim2.fromOffset(28, 2), BorderSizePixel = 0, Parent = holder,
	}, { new("UICorner", { CornerRadius = UDim.new(1, 0) }) })
	UI.bindAccent(underline, "BackgroundColor3")
	return l
end

function UI.Label(parent, text)
	local row = new("Frame", {
		Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundColor3 = Theme.Elev, LayoutOrder = UI.nextOrder(parent), Parent = parent,
	}, {
		UI.corner(8),
		new("UIPadding", { PaddingTop = UDim.new(0, 10), PaddingBottom = UDim.new(0, 10), PaddingLeft = UDim.new(0, 12), PaddingRight = UDim.new(0, 12) }),
	})
	local lbl = UI.mkText({
		Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, Text = text,
		TextSize = 13, TextColor3 = Theme.Sub, TextWrapped = true, TextYAlignment = Enum.TextYAlignment.Top, Parent = row,
	})
	return { SetText = function(t) if lbl.Text ~= t then lbl.Text = t end end }
end

function UI.Toggle(parent, o)
	local value = Defaults[o.key] == true
	local row = new("Frame", {
		Size = UDim2.new(1, 0, 0, 44), BackgroundColor3 = Theme.Elev,
		LayoutOrder = UI.nextOrder(parent), Parent = parent,
	}, { UI.corner(8) })
	UI.mkText({ Position = UDim2.fromOffset(12, 0), Size = UDim2.new(1, -80, 1, 0), Text = o.text, TextWrapped = true, Parent = row })
	local track = new("Frame", {
		AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -12, 0.5, 0), Size = UDim2.fromOffset(46, 24),
		BackgroundColor3 = Theme.Off, BorderSizePixel = 0, Parent = row,
	}, { new("UICorner", { CornerRadius = UDim.new(1, 0) }) })
	local knob = new("Frame", {
		AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, 3, 0.5, 0), Size = UDim2.fromOffset(18, 18),
		BackgroundColor3 = Color3.new(1, 1, 1), BorderSizePixel = 0, Parent = track,
	}, { new("UICorner", { CornerRadius = UDim.new(1, 0) }) })
	local btn = new("TextButton", { BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), Text = "", AutoButtonColor = false, Parent = row })

	local function render(animate)
		local pos = value and UDim2.new(0, 25, 0.5, 0) or UDim2.new(0, 3, 0.5, 0)
		local col = value and Theme.Accent or Theme.Off
		if animate then
			tween(knob, { Position = pos }, 0.22, Enum.EasingStyle.Back)
			tween(track, { BackgroundColor3 = col }, 0.15)
		else
			knob.Position, track.BackgroundColor3 = pos, col
		end
	end
	local function set(v, silent)
		value = v and true or false
		Settings[o.key] = value
		render(true)
		if not silent and o.callback then U.safe(o.key, o.callback, value) end
	end
	render(false)
	UI.onAccent(function() if value then track.BackgroundColor3 = Theme.Accent end end)
	U.connect("toggle", btn.MouseButton1Click, function() set(not value) end)
	Registry[o.key] = {
		get = function() return value end,
		set = function(x) if type(x) == "boolean" then set(x) end end,
	}
	return { Set = set }
end

function UI.Slider(parent, o)
	local def = o.key and Defaults[o.key] or o.default
	local value = def
	local step = o.step or 1
	local row = new("Frame", {
		Size = UDim2.new(1, 0, 0, 64), BackgroundColor3 = Theme.Elev,
		LayoutOrder = UI.nextOrder(parent), Parent = parent,
	}, { UI.corner(8) })
	UI.mkText({ Position = UDim2.fromOffset(12, 6), Size = UDim2.new(1, -100, 0, 20), Text = o.text, Parent = row })
	local valueLbl = UI.mkText({
		AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -12, 0, 6), Size = UDim2.fromOffset(80, 20),
		TextXAlignment = Enum.TextXAlignment.Right, Font = Enum.Font.GothamBold, Parent = row,
	})
	local track = new("Frame", {
		Position = UDim2.new(0, 12, 0, 44), Size = UDim2.new(1, -24, 0, 6),
		BackgroundColor3 = Theme.Off, BorderSizePixel = 0, Parent = row,
	}, { new("UICorner", { CornerRadius = UDim.new(1, 0) }) })
	local fill = new("Frame", { Size = UDim2.fromScale(0, 1), BorderSizePixel = 0, Parent = track }, { new("UICorner", { CornerRadius = UDim.new(1, 0) }) })
	UI.bindAccent(fill, "BackgroundColor3")
	local knob = new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0, 0.5), Size = UDim2.fromOffset(18, 18),
		BackgroundColor3 = Color3.new(1, 1, 1), BorderSizePixel = 0, Parent = track,
	}, { new("UICorner", { CornerRadius = UDim.new(1, 0) }) })
	local hit = new("TextButton", {
		BackgroundTransparency = 1, Position = UDim2.fromOffset(0, 24), Size = UDim2.new(1, 0, 1, -24),
		Text = "", AutoButtonColor = false, Parent = row,
	})
	local bubble = new("TextLabel", {
		AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0, 0, 0, -8), Size = UDim2.fromOffset(44, 20),
		BackgroundColor3 = Theme.Panel, Visible = false, ZIndex = 5, Font = Enum.Font.GothamBold, TextSize = 12,
		TextColor3 = Theme.Text, Parent = knob,
	}, { UI.corner(6), new("UIStroke", { Thickness = 1 }) })
	UI.bindAccent(bubble:FindFirstChildOfClass("UIStroke"), "Color")

	local function fmt(v)
		if step >= 1 then return tostring(math.floor(v + 0.5)) .. (o.suffix or "") end
		return string.format("%." .. tostring(o.decimals or 2) .. "f", v) .. (o.suffix or "")
	end
	local function render(v)
		local a = (v - o.min) / (o.max - o.min)
		fill.Size = UDim2.fromScale(a, 1)
		knob.Position = UDim2.fromScale(a, 0.5)
		valueLbl.Text = fmt(v)
		bubble.Text = fmt(v)
	end
	local function set(v, silent)
		v = U.clamp(v, o.min, o.max)
		v = math.floor(v / step + 0.5) * step
		v = tonumber(string.format("%.4f", v))
		value = v
		if o.key then Settings[o.key] = v end
		render(v)
		if not silent and o.callback then U.safe(o.key or o.text, o.callback, v) end
	end
	render(value)
	if o.key then Settings[o.key] = value end

	local dragging, dragInput = false, nil
	local function fromX(x)
		local a = U.clamp((x - track.AbsolutePosition.X) / math.max(track.AbsoluteSize.X, 1), 0, 1)
		set(o.min + (o.max - o.min) * a)
	end
	U.connect("slider", hit.InputBegan, function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			dragging, dragInput = true, input
			parent.ScrollingEnabled = false
			tween(knob, { Size = UDim2.fromOffset(24, 24) }, 0.12)
			bubble.Visible = true
			fromX(input.Position.X)
		end
	end)
	U.connect("slider", UserInputService.InputChanged, function(input)
		if dragging and (input == dragInput or input.UserInputType == Enum.UserInputType.MouseMovement) then
			fromX(input.Position.X)
		end
	end)
	U.connect("slider", UserInputService.InputEnded, function(input)
		if dragging and (input == dragInput or input.UserInputType == Enum.UserInputType.MouseButton1) then
			dragging = false
			parent.ScrollingEnabled = true
			tween(knob, { Size = UDim2.fromOffset(18, 18) }, 0.12)
			bubble.Visible = false
		end
	end)
	if o.key then
		Registry[o.key] = { get = function() return value end, set = function(x) if type(x) == "number" then set(x) end end }
	end
	return { Set = set }
end

function UI.Button(parent, o)
	local btn = new("TextButton", {
		Size = UDim2.new(1, 0, 0, 42), BackgroundColor3 = o.color or Theme.Elev, AutoButtonColor = false,
		Font = Enum.Font.GothamBold, TextSize = 14, TextColor3 = Theme.Text, Text = o.text,
		ClipsDescendants = true, LayoutOrder = UI.nextOrder(parent), Parent = parent,
	}, { UI.corner(8), new("UIStroke", { Color = Theme.Stroke, Thickness = 1 }) })
	U.connect("button", btn.InputBegan, function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			UI.ripple(btn, input)
			tween(btn, { Size = UDim2.new(0.98, 0, 0, 40) }, 0.07)
		end
	end)
	U.connect("button", btn.InputEnded, function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			tween(btn, { Size = UDim2.new(1, 0, 0, 42) }, 0.1, Enum.EasingStyle.Back)
		end
	end)
	U.connect("button", btn.MouseButton1Click, function()
		if o.callback then U.safe(o.text, o.callback) end
	end)
	return { SetText = function(t) btn.Text = t end, Instance = btn }
end

function UI.Dropdown(parent, o)
	local value = nil
	local holder = new("Frame", {
		Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundColor3 = Theme.Elev,
		LayoutOrder = UI.nextOrder(parent), Parent = parent,
	}, { UI.corner(8), new("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder }) })
	local header = new("TextButton", {
		Size = UDim2.new(1, 0, 0, 44), BackgroundTransparency = 1, Text = "", AutoButtonColor = false, LayoutOrder = 1, Parent = holder,
	})
	UI.mkText({ Position = UDim2.fromOffset(12, 0), Size = UDim2.new(0.45, 0, 1, 0), Text = o.text, Parent = header })
	local valueLbl = UI.mkText({
		AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -32, 0, 0), Size = UDim2.new(0.5, -10, 1, 0),
		TextXAlignment = Enum.TextXAlignment.Right, TextColor3 = Theme.Sub, Text = "none", TextTruncate = Enum.TextTruncate.AtEnd, Parent = header,
	})
	UI.mkText({ AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -10, 0, 0), Size = UDim2.fromOffset(16, 44), Text = "v", TextColor3 = Theme.Sub, Parent = header })
	local list = new("ScrollingFrame", {
		Size = UDim2.new(1, 0, 0, 0), BackgroundTransparency = 1, BorderSizePixel = 0, ScrollBarThickness = 3,
		AutomaticCanvasSize = Enum.AutomaticSize.Y, CanvasSize = UDim2.new(), Visible = false, LayoutOrder = 2, Parent = holder,
	}, { new("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder }) })

	local function refresh()
		for _, c in ipairs(list:GetChildren()) do
			if c:IsA("TextButton") then c:Destroy() end
		end
		local opts = o.getOptions()
		for i, name in ipairs(opts) do
			local b = new("TextButton", {
				Size = UDim2.new(1, 0, 0, 40), BackgroundColor3 = Theme.Panel, BorderSizePixel = 0, AutoButtonColor = false,
				Font = Enum.Font.GothamMedium, TextSize = 14, TextColor3 = Theme.Text, Text = name, LayoutOrder = i, Parent = list,
			})
			U.connect("dropdown", b.MouseButton1Click, function()
				value = name
				valueLbl.Text = name
				list.Visible = false
				if o.callback then U.safe(o.text, o.callback, name) end
			end)
		end
		list.Size = UDim2.new(1, 0, 0, math.min(math.max(#opts, 1), 5) * 40)
		if #opts == 0 then
			new("TextLabel", {
				Size = UDim2.new(1, 0, 0, 40), BackgroundTransparency = 1, Font = Enum.Font.Gotham, TextSize = 13,
				TextColor3 = Theme.Sub, Text = "no players", Parent = list,
			})
		end
	end
	U.connect("dropdown", header.MouseButton1Click, function()
		if not list.Visible then refresh() end
		list.Visible = not list.Visible
	end)
	return {
		Get = function() return value end,
		Refresh = refresh,
		Clear = function() value = nil valueLbl.Text = "none" end,
	}
end

----------------------------------------------------------------------
-- UI: layered round button (Z button, SHOOT button)
----------------------------------------------------------------------
function UI.buildRoundButton(o)
	local holder = new("Frame", {
		Name = o.name .. "Holder", Size = UDim2.fromOffset(o.initialSize, o.initialSize),
		Position = o.initialPos, BackgroundTransparency = 1, ZIndex = o.zIndex or 20,
		Visible = o.visible ~= false, Parent = UI.Root,
	})
	new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(0.5, 3, 0.5, 4), Size = UDim2.fromScale(1.08, 1.08),
		BackgroundColor3 = Color3.new(0, 0, 0), BackgroundTransparency = 0.55, BorderSizePixel = 0, ZIndex = 1, Parent = holder,
	}, { new("UICorner", { CornerRadius = UDim.new(1, 0) }) })
	local glow = new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromScale(1.18, 1.18),
		BackgroundTransparency = 1, ZIndex = 2, Parent = holder,
	}, { new("UICorner", { CornerRadius = UDim.new(1, 0) }) })
	local glowStroke = new("UIStroke", { Thickness = 3, Transparency = 0.35, Parent = glow })
	UI.bindAccent(glowStroke, "Color")
	local disc = new("TextButton", {
		AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Theme.Panel, AutoButtonColor = false, Text = "", ZIndex = 3, Parent = holder,
	}, { new("UICorner", { CornerRadius = UDim.new(1, 0) }) })
	local discGrad = new("UIGradient", { Rotation = 90, Parent = disc })
	local function updateDiscGrad() discGrad.Color = ColorSequence.new(Theme.Accent, Theme.Panel) end
	updateDiscGrad()
	UI.onAccent(updateDiscGrad)
	local discStroke = new("UIStroke", { Thickness = 2, Parent = disc })
	UI.bindAccent(discStroke, "Color")
	new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0.12, 0), Size = UDim2.fromScale(0.7, 0.3),
		BackgroundColor3 = Color3.new(1, 1, 1), BackgroundTransparency = 0.82, ZIndex = 4, Parent = disc,
	}, { new("UICorner", { CornerRadius = UDim.new(1, 0) }) })
	local lbl = new("TextLabel", {
		BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), Text = o.text, Font = Enum.Font.GothamBlack,
		TextScaled = true, TextColor3 = Theme.Text, ZIndex = 5, Parent = disc,
	}, { new("UIPadding", { PaddingTop = UDim.new(0.2, 0), PaddingBottom = UDim.new(0.2, 0), PaddingLeft = UDim.new(0.2, 0), PaddingRight = UDim.new(0.2, 0) }) })

	task.spawn(function()
		while holder.Parent and State.Running do
			tween(glow, { Size = UDim2.fromScale(1.32, 1.32) }, 1.1, Enum.EasingStyle.Sine)
			tween(glowStroke, { Transparency = 0.75 }, 1.1, Enum.EasingStyle.Sine)
			task.wait(1.1)
			if not (holder.Parent and State.Running) then break end
			tween(glow, { Size = UDim2.fromScale(1.18, 1.18) }, 1.1, Enum.EasingStyle.Sine)
			tween(glowStroke, { Transparency = 0.35 }, 1.1, Enum.EasingStyle.Sine)
			task.wait(1.1)
		end
	end)

	U.connect(o.name .. "press", disc.InputBegan, function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			tween(disc, { Size = UDim2.fromScale(0.9, 0.9) }, 0.08)
		end
	end)
	U.connect(o.name .. "press", disc.InputEnded, function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			tween(disc, { Size = UDim2.fromScale(1, 1) }, 0.12, Enum.EasingStyle.Back)
		end
	end)

	UI.makeDraggable(disc, holder, function() if o.onTap then U.safe(o.name .. "Tap", o.onTap) end end, {
		strict = true, continuousClamp = true, snapEdge = o.snapEdge, onDragEnd = o.onDragEnd,
	})

	local api
	local function setSize(px)
		px = U.clamp(px, o.minSize, o.maxSize)
		holder.Size = UDim2.fromOffset(px, px)
		UI.clampStrict(holder)
	end
	setSize(o.initialSize)
	api = { Holder = holder, Disc = disc, SetSize = setSize }
	return api
end

----------------------------------------------------------------------
-- UI: root, window, toasts
----------------------------------------------------------------------
function UI.build()
	local uiParent = U.getUiParent()
	local sg = U.trackInst(new("ScreenGui", {
		Name = CONFIG.GuiName, ResetOnSpawn = false, ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		IgnoreGuiInset = true, DisplayOrder = 1000,
	}))
	local insetOk = pcall(function() sg.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets end)
	if Caps.protectgui then pcall(Caps.protectgui, sg) end
	sg.Parent = uiParent
	UI.ScreenGui = sg

	EspGui = U.trackInst(new("ScreenGui", {
		Name = CONFIG.EspGuiName, ResetOnSpawn = false, ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		IgnoreGuiInset = true, DisplayOrder = 999,
	}))
	if Caps.protectgui then pcall(Caps.protectgui, EspGui) end
	EspGui.Parent = uiParent

	local root = new("Frame", { Name = "Root", BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), Parent = sg })
	if not insetOk then
		local ok, inset = pcall(function() return GuiService:GetGuiInset() end)
		if ok and inset then
			root.Position = UDim2.fromOffset(inset.X, inset.Y)
			root.Size = UDim2.new(1, -inset.X, 1, -inset.Y)
		end
	end
	UI.Root = root

	-- toasts
	local toastHost = new("Frame", {
		AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -12, 0, 12), Size = UDim2.new(0, 250, 1, -24),
		BackgroundTransparency = 1, Parent = root,
	}, {
		new("UIListLayout", { Padding = UDim.new(0, 6), HorizontalAlignment = Enum.HorizontalAlignment.Right, SortOrder = Enum.SortOrder.LayoutOrder }),
	})
	UI.ToastScale = new("UIScale", { Parent = toastHost })
	local toasts, toastId = {}, 0
	local kindColors = { info = Theme.Info, ok = Theme.Success, warn = Theme.Warn, err = Theme.Err }
	local kindIcons = { info = "i", ok = "v", warn = "!", err = "x" }
	Notify = function(text, kind)
		if not State.Running or not toastHost.Parent then return end
		toastId = toastId + 1
		local col = kindColors[kind or "info"] or Theme.Info
		local icon = kindIcons[kind or "info"] or "i"
		local t = new("CanvasGroup", {
			Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundColor3 = Theme.Panel,
			GroupTransparency = 1, LayoutOrder = toastId, Parent = toastHost,
		}, {
			UI.corner(8),
			new("UIStroke", { Color = Theme.Stroke, Thickness = 1 }),
		})
		new("Frame", {
			Size = UDim2.new(0, 4, 1, 0), BackgroundColor3 = col, BorderSizePixel = 0, Parent = t,
		})
		local body = new("Frame", {
			Position = UDim2.fromOffset(4, 0), Size = UDim2.new(1, -4, 0, 0), AutomaticSize = Enum.AutomaticSize.Y,
			BackgroundTransparency = 1, Parent = t,
		}, {
			new("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 8), VerticalAlignment = Enum.VerticalAlignment.Top }),
			new("UIPadding", { PaddingTop = UDim.new(0, 9), PaddingBottom = UDim.new(0, 9), PaddingLeft = UDim.new(0, 10), PaddingRight = UDim.new(0, 12) }),
		})
		local iconLbl = new("TextLabel", {
			Size = UDim2.fromOffset(16, 16), BackgroundColor3 = col, Text = icon, TextColor3 = Color3.new(1, 1, 1),
			Font = Enum.Font.GothamBold, TextSize = 12, Parent = body,
		}, { new("UICorner", { CornerRadius = UDim.new(1, 0) }) })
		UI.mkText({ Size = UDim2.new(1, -24, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, Text = tostring(text), TextSize = 13, TextWrapped = true, Parent = body })
		toasts[#toasts + 1] = t
		tween(t, { GroupTransparency = 0 }, 0.2)
		while #toasts > CONFIG.MaxToasts do
			local old = table.remove(toasts, 1)
			pcall(function() old:Destroy() end)
		end
		task.delay(CONFIG.ToastSeconds, function()
			if not t.Parent then return end
			tween(t, { GroupTransparency = 1 }, 0.25)
			task.delay(0.3, function()
				for i, x in ipairs(toasts) do if x == t then table.remove(toasts, i) break end end
				pcall(function() t:Destroy() end)
			end)
		end)
	end

	-- window
	local W, H = CONFIG.WindowW, CONFIG.WindowH
	local window = new("CanvasGroup", {
		Name = "Window", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(W, H), BackgroundColor3 = Theme.Bg, GroupTransparency = 1, Visible = false, Active = true, Parent = root,
	}, { UI.corner(12), new("UIStroke", { Color = Theme.Stroke, Thickness = 1.5 }) })
	UI.Window = window
	UI.WindowScale = new("UIScale", { Scale = 1, Parent = window })

	local top = new("Frame", { Size = UDim2.new(1, 0, 0, 40), BackgroundColor3 = Theme.Panel, BorderSizePixel = 0, Parent = window })
	local title = UI.mkText({
		Position = UDim2.fromOffset(14, 0), Size = UDim2.new(1, -110, 1, 0), Text = "ZEUS ULTIMATION",
		Font = Enum.Font.GothamBlack, TextSize = 16, Parent = top,
	})
	UI.bindAccent(title, "TextColor3")
	local line = new("Frame", { Position = UDim2.new(0, 0, 0, 40), Size = UDim2.new(1, 0, 0, 2), BorderSizePixel = 0, BackgroundColor3 = Color3.new(1, 1, 1), Parent = window })
	local lineGrad = new("UIGradient", { Parent = line })
	local function updateGrad() lineGrad.Color = ColorSequence.new(Theme.Accent, Theme.Secondary) end
	updateGrad()
	UI.onAccent(updateGrad)

	local tabBar = new("ScrollingFrame", {
		Position = UDim2.fromOffset(0, 42), Size = UDim2.new(0, 124, 1, -42), BackgroundColor3 = Theme.Panel,
		BorderSizePixel = 0, ScrollBarThickness = 0, AutomaticCanvasSize = Enum.AutomaticSize.Y, CanvasSize = UDim2.new(),
		ScrollingDirection = Enum.ScrollingDirection.Y, Parent = window,
	}, {
		new("UIListLayout", { Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder }),
		new("UIPadding", { PaddingTop = UDim.new(0, 6), PaddingLeft = UDim.new(0, 6), PaddingRight = UDim.new(0, 6), PaddingBottom = UDim.new(0, 6) }),
	})
	local content = new("Frame", {
		Position = UDim2.fromOffset(124, 42), Size = UDim2.new(1, -124, 1, -42), BackgroundTransparency = 1,
		ClipsDescendants = true, Parent = window,
	})

	local function toggleOpen(open)
		State.WindowOpen = open
		UI.openToken = (UI.openToken or 0) + 1
		local token = UI.openToken
		if open then
			window.Visible = true
			UI.WindowScale.Scale = UI.currentScale() * 0.9
			tween(window, { GroupTransparency = 0 }, 0.22)
			tween(UI.WindowScale, { Scale = UI.currentScale() }, 0.25, Enum.EasingStyle.Back)
		else
			tween(window, { GroupTransparency = 1 }, 0.18)
			tween(UI.WindowScale, { Scale = UI.currentScale() * 0.9 }, 0.18)
			task.delay(0.22, function()
				if token == UI.openToken and window.Parent then window.Visible = false end
			end)
		end
	end
	UI.setOpen = toggleOpen

	local function setMinimized(m)
		State.Minimized = m
		if m then
			tabBar.Visible, content.Visible = false, false
			tween(window, { Size = UDim2.fromOffset(W, 42) }, 0.2)
		else
			tween(window, { Size = UDim2.fromOffset(W, H) }, 0.2)
			task.delay(0.15, function()
				if not State.Minimized and window.Parent then tabBar.Visible, content.Visible = true, true end
			end)
		end
	end

	local function topButton(text, xOff, callback)
		local b = new("TextButton", {
			AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, xOff, 0, 0), Size = UDim2.fromOffset(40, 40),
			BackgroundTransparency = 1, Text = text, Font = Enum.Font.GothamBold, TextSize = 18, TextColor3 = Theme.Sub,
			AutoButtonColor = false, Parent = top,
		})
		U.connect("topbtn", b.MouseButton1Click, callback)
	end
	topButton("X", 0, function() toggleOpen(false) end)
	topButton("-", -40, function() setMinimized(not State.Minimized) end)
	UI.makeDraggable(title, window, nil, { continuousClamp = true })
	UI.makeDraggable(top, window, nil, { continuousClamp = true })

	-- floating Z button (layered: shadow, pulsing glow, gradient disc, highlight)
	local zDefaultPos = UDim2.fromOffset(16, 180)
	local zButton = UI.buildRoundButton({
		name = "ZButton", text = "Z", initialSize = Settings.ZButtonSize, minSize = CONFIG.ZButtonMin, maxSize = CONFIG.ZButtonMax,
		initialPos = State.ZButtonPos or zDefaultPos, zIndex = 25, snapEdge = true,
		onTap = function()
			toggleOpen(not State.WindowOpen)
			tween(zButton.Disc, { Rotation = zButton.Disc.Rotation + 360 }, 0.35)
		end,
		onDragEnd = function(h) State.ZButtonPos = h.Position end,
	})
	UI.ZButton = zButton
	Registry.ZButtonSize = {
		get = function() return Settings.ZButtonSize end,
		set = function(v) if type(v) == "number" then Settings.ZButtonSize = v zButton.SetSize(v) end end,
	}
	Registry.ZButtonPos = {
		get = function() local p = zButton.Holder.Position return { p.X.Offset, p.Y.Offset } end,
		set = function(t)
			if type(t) == "table" and type(t[1]) == "number" and type(t[2]) == "number" then
				State.ZButtonPos = UDim2.fromOffset(t[1], t[2])
				zButton.Holder.Position = State.ZButtonPos
				UI.clampStrict(zButton.Holder)
			end
		end,
	}

	-- SHOOT button (Auto Bullet): built only while the feature is enabled, and
	-- fully destroyed when disabled, per spec.
	function F.ensureShootButton()
		if UI.ShootBtn then return end
		local defPos = State.ShootButtonPos or UDim2.fromOffset(200, 420)
		UI.ShootBtn = UI.buildRoundButton({
			name = "ShootButton", text = "SHOOT", initialSize = Settings.ShootButtonSize,
			minSize = CONFIG.ShootButtonMin, maxSize = CONFIG.ShootButtonMax, initialPos = defPos, zIndex = 24,
			onTap = F.doShoot,
			onDragEnd = function(h) State.ShootButtonPos = h.Position end,
		})
	end
	function F.destroyShootButton()
		if UI.ShootBtn then
			pcall(function() UI.ShootBtn.Holder:Destroy() end)
			UI.ShootBtn = nil
		end
	end
	Registry.ShootButtonSize = {
		get = function() return Settings.ShootButtonSize end,
		set = function(v) if type(v) == "number" then Settings.ShootButtonSize = v if UI.ShootBtn then UI.ShootBtn.SetSize(v) end end end,
	}
	Registry.ShootButtonPos = {
		get = function() local p = (UI.ShootBtn and UI.ShootBtn.Holder.Position) or State.ShootButtonPos or UDim2.fromOffset(200, 420) return { p.X.Offset, p.Y.Offset } end,
		set = function(t)
			if type(t) == "table" and type(t[1]) == "number" and type(t[2]) == "number" then
				State.ShootButtonPos = UDim2.fromOffset(t[1], t[2])
				if UI.ShootBtn then UI.ShootBtn.Holder.Position = State.ShootButtonPos UI.clampStrict(UI.ShootBtn.Holder) end
			end
		end,
	}

	-- keep everything on screen immediately on viewport/orientation change
	local function onViewportChanged()
		UI.recalcScale()
		if State.WindowOpen then UI.clampOnScreen(window) end
		UI.clampStrict(zButton.Holder)
		if UI.ShootBtn then UI.clampStrict(UI.ShootBtn.Holder) end
	end
	local function hookCamera(cam)
		if cam then U.connect("viewport", cam:GetPropertyChangedSignal("ViewportSize"), onViewportChanged) end
	end
	hookCamera(Workspace.CurrentCamera)
	U.connect("cameraChanged", Workspace:GetPropertyChangedSignal("CurrentCamera"), function()
		hookCamera(Workspace.CurrentCamera)
		onViewportChanged()
	end)

	-- fly pad
	local flyPad = new("Frame", {
		AnchorPoint = Vector2.new(1, 1), Position = UDim2.new(1, -16, 1, -90), Size = UDim2.fromOffset(60, 128),
		BackgroundTransparency = 1, Visible = false, Parent = root,
	}, { new("UIListLayout", { Padding = UDim.new(0, 8) }) })
	UI.FlyPad = flyPad
	local function padButton(text, dirValue, order)
		local b = new("TextButton", {
			Size = UDim2.fromOffset(60, 60), BackgroundColor3 = Theme.Panel, BackgroundTransparency = 0.15, Text = text,
			Font = Enum.Font.GothamBold, TextSize = 16, TextColor3 = Theme.Text, AutoButtonColor = false, LayoutOrder = order, Parent = flyPad,
		}, { new("UICorner", { CornerRadius = UDim.new(1, 0) }), new("UIStroke", { Color = Theme.Stroke, Thickness = 1.5 }) })
		U.connect("flypad", b.InputBegan, function(input)
			if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
				State.FlyVertical = dirValue
			end
		end)
		U.connect("flypad", b.InputEnded, function(input)
			if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
				if State.FlyVertical == dirValue then State.FlyVertical = 0 end
			end
		end)
	end
	padButton("UP", 1, 1)
	padButton("DN", -1, 2)

	-- pages & tabs
	local Pages, TabButtons, currentTab = {}, {}, nil
	local function selectTab(name, instant)
		if currentTab == name then return end
		local old = Pages[currentTab]
		local pg = Pages[name]
		currentTab = name
		for n, b in pairs(TabButtons) do b.setSelected(n == name) end
		if old then old.Visible = false end
		if instant then
			pg.Position = UDim2.new(0, 0, 0, 0)
			pg.Visible = true
		else
			pg.Position = UDim2.new(0.08, 0, 0, 0)
			pg.Visible = true
			tween(pg, { Position = UDim2.new(0, 0, 0, 0) }, 0.22)
		end
	end
	local TabIcons = {
		Main = "☰", ESP = "◉", Movement = "➤", Combat = "⚔",
		Teleport = "⇲", Misc = "⚙", Settings = "◇", Diagnostics = "▣", Credits = "☆",
	}
	local function makePage(name, order)
		local pg = new("ScrollingFrame", {
			Name = name, Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, BorderSizePixel = 0, ScrollBarThickness = 3,
			AutomaticCanvasSize = Enum.AutomaticSize.Y, CanvasSize = UDim2.new(), ScrollingDirection = Enum.ScrollingDirection.Y,
			Visible = false, Parent = content,
		}, {
			new("UIListLayout", { Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder }),
			new("UIPadding", { PaddingTop = UDim.new(0, 10), PaddingLeft = UDim.new(0, 10), PaddingRight = UDim.new(0, 14), PaddingBottom = UDim.new(0, 12) }),
		})
		UI.bindAccent(pg, "ScrollBarImageColor3")
		Pages[name] = pg
		local label = (TabIcons[name] and (TabIcons[name] .. "  ") or "") .. name
		local b = new("TextButton", {
			Size = UDim2.new(1, 0, 0, 40), BackgroundColor3 = Theme.Elev, BackgroundTransparency = 1, AutoButtonColor = false,
			Font = Enum.Font.GothamBold, TextSize = 14, TextColor3 = Theme.Sub, Text = label, LayoutOrder = order, Parent = tabBar,
		}, { UI.corner(8) })
		local bar = new("Frame", {
			AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, 0, 0.5, 0), Size = UDim2.fromOffset(3, 0),
			BorderSizePixel = 0, Parent = b,
		}, { new("UICorner", { CornerRadius = UDim.new(1, 0) }) })
		UI.bindAccent(bar, "BackgroundColor3")
		TabButtons[name] = {
			setSelected = function(sel)
				tween(b, { BackgroundTransparency = sel and 0 or 1, TextColor3 = sel and Theme.Text or Theme.Sub }, 0.15)
				tween(bar, { Size = UDim2.fromOffset(3, sel and 22 or 0) }, 0.15)
			end,
		}
		U.connect("tab", b.MouseButton1Click, function() selectTab(name) end)
		return pg
	end

	local P = {}
	for i, n in ipairs({ "Main", "ESP", "Movement", "Combat", "Teleport", "Misc", "Settings", "Diagnostics", "Credits" }) do
		P[n] = makePage(n, i)
	end

	UI.buildPages(P)
	selectTab("Main", true)
	UI.selectTab = selectTab
end

----------------------------------------------------------------------
-- UI: pages
----------------------------------------------------------------------
function UI.playerNames()
	local names = {}
	for _, p in ipairs(Players:GetPlayers()) do
		if p ~= LocalPlayer then names[#names + 1] = p.Name end
	end
	table.sort(names)
	return names
end

function UI.buildPages(P)
	-- Main
	local pg = P.Main
	UI.Section(pg, "Round")
	UI.StatusLabel = UI.Label(pg, "waiting...")
	UI.Toggle(pg, { key = "NotifyRoles", text = "Notify roles when round starts" })
	UI.Section(pg, "Items")
	UI.Button(pg, { text = "Grab dropped gun (returns you)", callback = F.grabGun })
	UI.Toggle(pg, { key = "CoinCollect", text = "Auto-collect coins", callback = function(v)
		Collector.target = nil
		if v then
			task.delay(1.2, function()
				if Settings.CoinCollect and State.CoinCount == 0 then
					Notify("No coins detected (no round, or CONFIG coin names changed)", "warn")
				end
			end)
		end
	end })
	UI.Slider(pg, { key = "CoinSpeed", text = "Collector speed", min = 10, max = 120, step = 1, suffix = " st/s" })
	UI.CoinLabel = UI.Label(pg, "coins: 0")
	UI.Toggle(pg, { key = "AntiAfk", text = "Anti-AFK" })

	-- ESP
	pg = P.ESP
	UI.Section(pg, "Roles")
	UI.Toggle(pg, { key = "EspMurderer", text = "Murderer ESP (red)" })
	UI.Toggle(pg, { key = "EspSheriff", text = "Sheriff ESP (blue)" })
	UI.Toggle(pg, { key = "EspInnocent", text = "Innocent ESP (green)" })
	UI.Slider(pg, { key = "EspDistance", text = "Distance limit", min = 50, max = 2000, step = 10, suffix = " st" })
	UI.Section(pg, "Items")
	UI.Toggle(pg, { key = "EspGun", text = "Dropped gun ESP" })
	UI.Toggle(pg, { key = "EspCoins", text = "Coin ESP (nearest " .. CONFIG.CoinEspMax .. ")" })
	UI.Slider(pg, { key = "CoinEspDistance", text = "Coin ESP distance", min = 30, max = 600, step = 10, suffix = " st" })

	-- Movement
	pg = P.Movement
	UI.Section(pg, "Speed")
	UI.Toggle(pg, { key = "WalkSpeedOn", text = "Custom WalkSpeed", callback = F.applyMovementStats })
	UI.Slider(pg, { key = "WalkSpeed", text = "WalkSpeed", min = 16, max = 120, step = 1, callback = F.applyMovementStats })
	UI.Toggle(pg, { key = "JumpPowerOn", text = "Custom JumpPower", callback = F.applyMovementStats })
	UI.Slider(pg, { key = "JumpPower", text = "JumpPower", min = 50, max = 200, step = 1, callback = F.applyMovementStats })
	UI.Section(pg, "Abilities")
	UI.Toggle(pg, { key = "InfiniteJump", text = "Infinite jump" })
	UI.Toggle(pg, { key = "Noclip", text = "Noclip", callback = function(v) if not v then F.restoreNoclip() end end })
	UI.Toggle(pg, { key = "Fly", text = "Fly (stick + camera, UP/DN pad)", callback = function(v)
		UI.FlyPad.Visible = v
		if v then F.startFly() else F.stopFly() end
	end })
	UI.Slider(pg, { key = "FlySpeed", text = "Fly speed", min = 10, max = 200, step = 1 })
	UI.Toggle(pg, { key = "ClickTp", text = "Tap to teleport" })

	-- Combat
	pg = P.Combat
	UI.Section(pg, "Murderer")
	UI.Toggle(pg, { key = "Reach", text = "Reach helper (needs Murderer role)" })
	UI.Slider(pg, { key = "ReachRange", text = "Reach range", min = 5, max = 40, step = 1, suffix = " st" })
	UI.Slider(pg, { key = "StabInterval", text = "Stab interval", min = 0.3, max = 2, step = 0.05, decimals = 2, suffix = " s" })
	UI.Label(pg, "Range and interval are untuned; adjust per server. Without firetouchinterest only the native knife range applies.")
	UI.Section(pg, "Sheriff")
	UI.Toggle(pg, { key = "AimOn", text = "Gun aim helper (gun equipped)" })
	UI.Slider(pg, { key = "AimFov", text = "Aim FOV (degrees)", min = 5, max = 90, step = 1, suffix = " deg" })
	UI.Slider(pg, { key = "AimStrength", text = "Aim strength", min = 0.02, max = 1, step = 0.01, decimals = 2 })
	UI.Label(pg, "Strength and FOV are untuned. Aims the camera at the murderer only when visible and inside the FOV.")

	UI.Section(pg, "Auto Bullet")
	UI.Toggle(pg, { key = "AutoBulletOn", text = "Show SHOOT button", callback = function(v)
		if v then F.ensureShootButton() else F.destroyShootButton() end
	end })
	UI.Slider(pg, { key = "ShootButtonSize", text = "SHOOT button size", min = CONFIG.ShootButtonMin, max = CONFIG.ShootButtonMax, step = 1, callback = function(v)
		if UI.ShootBtn then UI.ShootBtn.SetSize(v) end
	end })
	UI.AimPartDropdown = UI.Dropdown(pg, {
		text = "Aim part", getOptions = function() return { "HumanoidRootPart", "Head", "Torso", "UpperTorso" } end,
		callback = function(n) Settings.AimPartChoice = n end,
	})
	Registry.AimPartChoice = {
		get = function() return Settings.AimPartChoice end,
		set = function(v) if type(v) == "string" then Settings.AimPartChoice = v end end,
	}
	UI.Slider(pg, { key = "PredictStrength", text = "Prediction lead time", min = 0, max = CONFIG.ShootPredictionMax, step = 0.02, decimals = 2, suffix = " s" })
	UI.Toggle(pg, { key = "GravityComp", text = "Gravity compensation" })
	UI.Slider(pg, { key = "GravityCompAmount", text = "Gravity comp amount", min = 0, max = 10, step = 0.5, decimals = 1, suffix = " st" })
	UI.Toggle(pg, { key = "WallCheck", text = "Wall check before firing" })
	UI.Label(pg, "Prediction lead time and gravity comp are uncalibrated sliders, not measured game constants: tune them per server. Press SHOOT to fire once; it equips the gun, finds the murderer, predicts the aim point, and fires using whatever mechanism Diagnostics detected.")

	UI.Section(pg, "Hitbox")
	UI.Slider(pg, { key = "HitboxSize", text = "Murderer hitbox scale", min = CONFIG.HitboxMin, max = CONFIG.HitboxMax, step = 0.5, decimals = 1, suffix = "x" })
	UI.Label(pg, "Scales the murderer's selected aim part client-side and makes it nearly invisible. This only helps if the server accepts client-side hit data; it is restored on round end, murderer change, scale 1x, or Unload.")

	UI.Section(pg, "Kill All / Kill Selected")
	UI.Toggle(pg, { key = "KillAllOn", text = "Kill All (auto, needs Murderer role)" })
	UI.Slider(pg, { key = "KillAllDelay", text = "Delay between targets", min = CONFIG.KillAllDelayMin, max = CONFIG.KillAllDelayMax, step = 0.1, decimals = 1, suffix = " s" })
	UI.CombatStatusLabel = UI.Label(pg, "Gun mechanism: -\nKnife mechanism: -\nKill All: stopped")
	UI.KillSelectedDropdown = UI.Dropdown(pg, { text = "Target", getOptions = UI.playerNames, callback = function(n) State.SelectedPlayer2 = n end })
	UI.Toggle(pg, { key = "KillSelectedChase", text = "Keep attacking selected until dead" })
	UI.Button(pg, { text = "Kill Selected", callback = F.killSelectedOnce })

	-- Teleport
	pg = P.Teleport
	UI.Section(pg, "Players")
	UI.PlayerDropdown = UI.Dropdown(pg, { text = "Player", getOptions = UI.playerNames, callback = function(n) State.SelectedPlayer = n end })
	UI.Button(pg, { text = "Teleport to player", callback = F.teleportToSelected })
	UI.SpectateButton = UI.Button(pg, { text = "Spectate player", callback = function()
		if State.SpectateTarget then
			F.spectate(nil)
			UI.SpectateButton.SetText("Spectate player")
			return
		end
		local p = State.SelectedPlayer and Players:FindFirstChild(State.SelectedPlayer)
		if not p then Notify("Select a player first", "warn") return end
		F.spectate(p)
		UI.SpectateButton.SetText("Stop spectating")
	end })
	UI.Section(pg, "Places")
	UI.Button(pg, { text = "Teleport to lobby", callback = F.teleportLobby })
	UI.Button(pg, { text = "Teleport to map spawn", callback = F.teleportMap })

	-- Misc
	pg = P.Misc
	UI.Section(pg, "Visual")
	UI.Toggle(pg, { key = "Fullbright", text = "Fullbright", callback = F.applyLighting })
	UI.Toggle(pg, { key = "NoFog", text = "Remove fog", callback = F.applyLighting })
	UI.Toggle(pg, { key = "FovOn", text = "Custom FOV" })
	UI.Slider(pg, { key = "Fov", text = "Field of view", min = 40, max = 120, step = 1 })
	UI.Toggle(pg, { key = "FpsBoost", text = "FPS booster", callback = F.applyFpsBoost })
	UI.Section(pg, "Server")
	UI.Button(pg, { text = "Rejoin", callback = F.rejoin })
	UI.Button(pg, { text = "Server hop", callback = F.serverHop })
	UI.Button(pg, { text = "Copy JobId", callback = F.copyJobId })
	UI.Label(pg, "JobId: " .. tostring(game.JobId))

	-- Settings
	pg = P.Settings
	UI.Section(pg, "Accent color")
	local swatchRow = new("Frame", { Size = UDim2.new(1, 0, 0, 50), BackgroundColor3 = Theme.Elev, LayoutOrder = UI.nextOrder(pg), Parent = pg }, {
		UI.corner(8),
		new("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 8), VerticalAlignment = Enum.VerticalAlignment.Center }),
		new("UIPadding", { PaddingLeft = UDim.new(0, 12) }),
	})
	local presets = {
		Color3.fromRGB(255, 196, 45), Color3.fromRGB(0, 170, 255), Color3.fromRGB(150, 100, 255),
		Color3.fromRGB(60, 230, 150), Color3.fromRGB(255, 70, 90), Color3.fromRGB(240, 240, 240),
	}
	for _, c in ipairs(presets) do
		local s = new("TextButton", {
			Size = UDim2.fromOffset(34, 34), BackgroundColor3 = c, Text = "", AutoButtonColor = false, Parent = swatchRow,
		}, { new("UICorner", { CornerRadius = UDim.new(1, 0) }), new("UIStroke", { Color = Theme.Stroke, Thickness = 1.5 }) })
		U.connect("swatch", s.MouseButton1Click, function() UI.setAccent(c) end)
	end
	UI.Slider(pg, { text = "Custom hue", min = 0, max = 360, step = 1, default = 43, callback = function(h)
		UI.setAccent(Color3.fromHSV(h / 360, 0.85, 1))
	end })
	Registry.Accent = {
		get = function()
			local c = Theme.Accent
			return { math.floor(c.R * 255 + 0.5), math.floor(c.G * 255 + 0.5), math.floor(c.B * 255 + 0.5) }
		end,
		set = function(t)
			if type(t) == "table" and type(t[1]) == "number" and type(t[2]) == "number" and type(t[3]) == "number" then
				UI.setAccent(Color3.fromRGB(U.clamp(t[1], 0, 255), U.clamp(t[2], 0, 255), U.clamp(t[3], 0, 255)))
			end
		end,
	}
	UI.Section(pg, "Interface")
	UI.Slider(pg, { key = "UiScale", text = "UI scale", min = 0.6, max = 1.4, step = 0.05, decimals = 2, callback = function() UI.recalcScale() end })
	UI.Section(pg, "Config")
	UI.Button(pg, { text = "Save config", callback = F.saveConfig })
	UI.Button(pg, { text = "Load config", callback = function() F.loadConfig(false) end })
	UI.Button(pg, { text = "Reset to defaults", callback = F.resetDefaults })
	UI.Section(pg, "Executor")
	local capLines = {}
	for _, n in ipairs({ "writefile", "readfile", "isfile", "makefolder", "gethui", "firetouchinterest", "setclipboard", "request", "protectgui", "queue_on_teleport" }) do
		capLines[#capLines + 1] = n .. ": " .. (Caps[n] and "yes" or "no")
	end
	UI.Label(pg, table.concat(capLines, "\n"))
	UI.Section(pg, "Danger")
	UI.Button(pg, { text = "Unload script", color = Theme.Danger, callback = function() F.cleanup() end })

	-- Credits
	pg = P.Credits
	UI.Label(pg, "Zeus Ultimation v" .. CONFIG.Version .. "\nSingle-file Murder Mystery 2 helper. Self-contained UI, no external libraries, no hooks.")
	UI.Label(pg, "Role detection follows the common MM2 approach: Knife = Murderer, Gun = Sheriff, checked in Backpack and Character.")
	UI.Label(pg, "Game names live in CONFIG at the top of the file. If a feature reports nothing detected after an MM2 update, check those names first.")
end

----------------------------------------------------------------------
-- Frame loops
----------------------------------------------------------------------
function F.renderStep(dt)
	local cam = Workspace.CurrentCamera
	if not cam then return end
	F.applyFov(cam)
	F.aimStep(dt, cam)
end

function F.statusTick()
	if UI.StatusLabel then
		local m, s = State.Murderer, State.Sheriff
		UI.StatusLabel.SetText(string.format("Round: %s\nMurderer: %s\nSheriff: %s\nYou: %s",
			State.RoundActive and "active" or "idle",
			m and U.name(m) or "unknown",
			s and U.name(s) or "none",
			State.Roles[LocalPlayer] or (State.RoundActive and "Innocent" or "-")))
	end
	if UI.CoinLabel then
		local cname = State.CoinContainer and State.CoinContainer.Parent and State.CoinContainer.Parent.Name or "-"
		UI.CoinLabel.SetText("coins tracked: " .. State.CoinCount .. "\nmap: " .. cname ..
			"\ngun drop: " .. ((State.GunDrop and State.GunDrop.Parent) and "yes" or "no"))
	end
	if UI.CombatStatusLabel then
		local gm = State.GunMechanism
		local km = State.KnifeMechanism
		local gmTxt = gm and (gm.kind == "remote" and (gm.class .. " '" .. gm.name .. "'") or "Activate() fallback") or "not detected yet"
		local kmTxt = km and (km.kind == "remote" and (km.class .. " '" .. km.name .. "'") or "Activate()+firetouchinterest") or "not detected yet"
		local killTxt = State.KillAllActive and ("running, target: " .. (State.KillAllCurrent and U.name(State.KillAllCurrent) or "-") .. ", kills: " .. State.KillAllCount) or "stopped"
		UI.CombatStatusLabel.SetText("Gun mechanism: " .. gmTxt .. "\nKnife mechanism: " .. kmTxt .. "\nKill All: " .. killTxt)
	end
	if UI.DiagLabel then
		local lines = {}
		for _, k in ipairs({ "KnifeTool", "GunTool", "GunDrop", "CoinContainer", "GunMechanism", "KnifeMechanism", "RoundActive" }) do
			lines[#lines + 1] = k .. ": " .. tostring(State.Diagnostics[k] or "unknown")
		end
		UI.DiagLabel.SetText(table.concat(lines, "\n"))
	end
end

function F.slowTick()
	F.statusTick()
	F.applyMovementStats()
	F.spectateStep()
	if Settings.Fullbright or Settings.NoFog then F.applyLighting() end
	UI.recalcScale()
	F.autoGrabCheck()
	F.hitboxStep()
end

----------------------------------------------------------------------
-- Cleanup
----------------------------------------------------------------------
local Unloaded = false
function F.cleanup()
	if Unloaded then return end
	Unloaded = true
	State.Running = false
	pcall(function() RunService:UnbindFromRenderStep(CONFIG.RenderStepName) end)
	pcall(F.stopFly)
	pcall(F.restoreNoclip)
	pcall(F.restoreMovement)
	pcall(F.restoreLighting)
	pcall(F.restoreHitbox)
	State.KillAllToken = (State.KillAllToken or 0) + 1
	State.KillSelectedToken = (State.KillSelectedToken or 0) + 1
	Settings.KillAllOn = false
	State.KillAllActive, State.KillSelectedActive = false, false
	pcall(function()
		local cam = Workspace.CurrentCamera
		if cam and CameraFovOrig then cam.FieldOfView = CameraFovOrig end
		F.spectate(nil)
	end)
	pcall(function()
		if Fps.active or #Fps.records > 0 then
			Fps.token = Fps.token + 1
			for _, r in ipairs(Fps.records) do
				if r[1] and r[1].Parent then pcall(function() r[1][r[2]] = r[3] end) end
			end
			Fps.records = {}
			if Fps.quality then settings().Rendering.QualityLevel = Fps.quality end
		end
	end)
	for _, c in ipairs(Connections) do pcall(function() c:Disconnect() end) end
	Connections = {}
	for p in pairs(PlayerEsp) do pcall(F.destroyPlayerEsp, p) end
	for _, inst in ipairs(TrackedInstances) do pcall(function() inst:Destroy() end) end
	TrackedInstances = {}
	if type(env[FLAG]) == "table" then
		env[FLAG] = State.Memory and { Memory = State.Memory } or nil
	end
end

----------------------------------------------------------------------
-- Init
----------------------------------------------------------------------
env[FLAG] = { Unload = F.cleanup, Memory = previousMemory }

local okBuild, errBuild = pcall(UI.build)
if not okBuild then
	warn("[Zeus] UI build failed: " .. tostring(errBuild))
	F.cleanup()
	return
end

UI.recalcScale()
U.safe("initialDiag", F.runDiagnostics)

-- world tracking
U.connect("worldAdded", Workspace.DescendantAdded, F.onWorldAdded)
U.connect("worldRemoving", Workspace.DescendantRemoving, F.onWorldRemoving)
task.spawn(function()
	U.safe("worldScan", function()
		local n = 0
		for _, d in ipairs(Workspace:GetDescendants()) do
			if not State.Running then return end
			F.onWorldAdded(d)
			n = n + 1
			if n % 2000 == 0 then task.wait() end
		end
	end)
end)

-- players
U.connect("playerRemoving", Players.PlayerRemoving, function(p)
	State.Roles[p] = nil
	F.destroyPlayerEsp(p)
	if State.SelectedPlayer == p.Name then
		State.SelectedPlayer = nil
		if UI.PlayerDropdown then UI.PlayerDropdown.Clear() end
	end
end)

-- character
U.connect("charAdded", LocalPlayer.CharacterAdded, F.onCharacterAdded)
if LocalPlayer.Character then F.onCharacterAdded(LocalPlayer.Character) end

-- input
U.connect("jumpRequest", UserInputService.JumpRequest, function()
	if not Settings.InfiniteJump then return end
	local hum = U.getHum(LocalPlayer)
	if hum then hum:ChangeState(Enum.HumanoidStateType.Jumping) end
end)
U.connect("touchTap", UserInputService.TouchTap, function(positions, gameProcessed)
	if gameProcessed or not positions or not positions[1] then return end
	F.clickTeleport(positions[1])
end)
U.connect("mouseTp", UserInputService.InputBegan, function(input, gameProcessed)
	if gameProcessed then return end
	if input.UserInputType == Enum.UserInputType.MouseButton1 then
		F.clickTeleport(UserInputService:GetMouseLocation())
	end
end)
U.connect("antiAfk", LocalPlayer.Idled, function()
	if not Settings.AntiAfk then return end
	local vu = game:GetService("VirtualUser")
	vu:CaptureController()
	vu:ClickButton2(Vector2.new())
end)

-- per-frame (cheap, guarded by toggles)
U.connect("heartbeat", RunService.Heartbeat, function(dt)
	F.collectorStep(dt)
	F.flyStep()
end)
U.connect("stepped", RunService.Stepped, F.noclipStep)
RunService:BindToRenderStep(CONFIG.RenderStepName, Enum.RenderPriority.Camera.Value + 1, function(dt)
	U.safe("render", F.renderStep, dt)
end)

-- throttled loops
U.spawnLoop("roles", CONFIG.RolePollInterval, F.updateRoles)
U.spawnLoop("esp", CONFIG.EspInterval, F.updateEsp)
U.spawnLoop("coinEsp", CONFIG.CoinEspInterval, F.updateCoinEsp)
U.spawnLoop("reach", 0.1, F.reachStep)
U.spawnLoop("slow", 0.5, F.slowTick)
U.spawnLoop("diag", 2, F.runDiagnostics)
U.spawnLoop("killAllWatch", 0.5, function()
	if Settings.KillAllOn and not State.KillAllActive then F.killAllLoop() end
	if not Settings.KillAllOn and State.KillAllActive then
		State.KillAllToken = (State.KillAllToken or 0) + 1
	end
end)

if CONFIG.AutoLoadConfig then F.loadConfig(true) end
F.applyLighting()
F.applyFpsBoost()

UI.setOpen(true)
Notify("Zeus Ultimation loaded", "ok")
