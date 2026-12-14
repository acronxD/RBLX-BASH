-- Roll for Cars [🏎️] — All-in-One Automation Hub (WindUI v2)
-- Runs cleanly under live-reload (tears down UI, connections, and loops on reload).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local VirtualUser = game:GetService("VirtualUser")

local lp = Players.LocalPlayer
local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local ClientFolder = lp:WaitForChild("PlayerScripts"):WaitForChild("Client")

local function tryRequire(inst)
	if not inst then
		return nil
	end
	local ok, mod = pcall(require, inst)
	if ok then
		return mod
	end
	return nil
end

local Fusion = tryRequire(Shared:FindFirstChild("Fusion"))
local MoneyFormat = tryRequire(Shared:FindFirstChild("MoneyFormat"))
local CarCatalog = tryRequire(Shared:FindFirstChild("CarCatalog"))
local CarMutation = tryRequire(Shared:FindFirstChild("CarMutation"))
local PremiumCars = tryRequire(Shared:FindFirstChild("PremiumCars"))
local AutoRoll = tryRequire(ClientFolder:FindFirstChild("AutoRoll"))
local Fleet = tryRequire(ClientFolder:FindFirstChild("Fleet"))
local Inventory = tryRequire(ClientFolder:FindFirstChild("Inventory"))
local Merge = tryRequire(ClientFolder:FindFirstChild("Merge"))
local ParkStack = tryRequire(ClientFolder:FindFirstChild("ParkStack"))
local DailyRewards = tryRequire(ClientFolder:FindFirstChild("DailyRewards"))
local MoneyMirror = tryRequire(ClientFolder:FindFirstChild("MoneyMirror"))
local RebirthClient = tryRequire(ClientFolder:FindFirstChild("RebirthClient"))
local IndexMirror = tryRequire(ClientFolder:FindFirstChild("IndexMirror"))
local DevBus = tryRequire(ClientFolder:FindFirstChild("DevBus"))

local DragFolder = ClientFolder:FindFirstChild("Drag")
local DragRaceHud = tryRequire(DragFolder and DragFolder:FindFirstChild("DragRaceHud"))
local DragRoom = tryRequire(DragFolder and DragFolder:FindFirstChild("DragRoom"))
local DragRewardsClaim = tryRequire(DragFolder and DragFolder:FindFirstChild("DragRewardsClaim"))

local UpgradePadRemote = Remotes:FindFirstChild("UpgradePad")
local OfflineClaimRemote = Remotes:FindFirstChild("OfflineClaim")
local ScrapParkedRemote = Remotes:FindFirstChild("ScrapParked")
local ScrapContainerRemote = Remotes:FindFirstChild("ScrapContainer")
local SeatsBuyRemote = Remotes:FindFirstChild("SeatsBuy")
local GarageBuyRemote = Remotes:FindFirstChild("GarageBuy")

-- Tear down any previous standalone/loadstring run before creating a new UI
if getgenv and getgenv().__RFC_AIO_CLEANUP then
	pcall(getgenv().__RFC_AIO_CLEANUP)
	getgenv().__RFC_AIO_CLEANUP = nil
end

-- Load WindUI
local WindUI = loadstring(game:HttpGet("https://github.com/Footagesus/WindUI/releases/latest/download/main.lua"))()

-- Lifecycle helpers (live-reload & standalone loadstring safe)
local alive = true
local connections = {}
local cleanups = {}

local function runStandaloneCleanup()
	alive = false
	for _, c in ipairs(connections) do
		pcall(function()
			c:Disconnect()
		end)
	end
	table.clear(connections)
	for _, fn in ipairs(cleanups) do
		pcall(fn)
	end
	table.clear(cleanups)
end

if getgenv then
	getgenv().__RFC_AIO_CLEANUP = runStandaloneCleanup
end

local function isAlive()
	if STATE and STATE.alive then
		return alive and STATE.alive()
	end
	return alive
end

local function connect(signal, fn)
	if STATE and STATE.connect then
		return STATE.connect(signal, fn)
	end
	local c = signal:Connect(fn)
	table.insert(connections, c)
	return c
end

local function onCleanup(fn)
	if STATE and STATE.onCleanup then
		STATE.onCleanup(fn)
	else
		table.insert(cleanups, fn)
	end
end

local function fmtMoney(n)
	if type(n) ~= "number" then
		return "$0"
	end
	if MoneyFormat and MoneyFormat.short then
		local ok, s = pcall(MoneyFormat.short, n)
		if ok and type(s) == "string" then
			return s
		end
	end
	if n >= 1e12 then
		return string.format("$%.2fT", n / 1e12)
	elseif n >= 1e9 then
		return string.format("$%.2fB", n / 1e9)
	elseif n >= 1e6 then
		return string.format("$%.2fM", n / 1e6)
	elseif n >= 1e3 then
		return string.format("$%.1fK", n / 1e3)
	end
	return string.format("$%.0f", n)
end

local function getMyPlot()
	local plots = workspace:FindFirstChild("Plots")
	if not plots then
		return nil
	end
	for _, p in ipairs(plots:GetChildren()) do
		if p:GetAttribute("OwnerUserId") == lp.UserId then
			return p
		end
	end
	return nil
end

local function getLeaderMoney()
	local ls = lp:FindFirstChild("leaderstats")
	if ls and ls:FindFirstChild("Money") then
		return tostring(ls.Money.Value)
	end
	return "?"
end

-- All container families & rarities
local ALL_FAMILIES = {
	"STREET",
	"DRIFT",
	"RALLY",
	"SPORT",
	"SUPERCARS",
	"EXOTIC",
	"HYPERCAR",
	"PROTOTYPES",
	"FLAGSHIPS",
	"TRACKKINGS",
	"ULTIMATE",
}

local ALL_RARITIES = {
	"COMMON",
	"RARE",
	"EPIC",
	"LEGENDARY",
	"MYTHIC",
}

local UNIT_MULT = {
	["K ($1,000)"] = 1e3,
	["M ($1,000,000)"] = 1e6,
	["B ($1,000,000,000)"] = 1e9,
}

-- Shared config state
local cfg = {
	autoCollect = true,
	collectInterval = 5,
	antiAfk = true,

	selectedFamilies = { "HYPERCAR", "PROTOTYPES", "FLAGSHIPS", "TRACKKINGS", "ULTIMATE" },
	selectedRarities = { "EPIC", "LEGENDARY", "MYTHIC" },
	selectedExactContainers = {},
	autoScrapContainers = false,

	autoEquipBest = false,
	equipBestSmartOnly = true,
	equipBestInterval = 10,

	autoMerge = false,
	mergeMinCopies = 5,
	mergeIncludeTrack = false,
	mergeMutated = true,

	autoSell = false,
	sellMode = "Fixed Sell Value",
	sellValueNum = 500,
	sellValueUnit = "K ($1,000)",
	sellWeakestPct = 100,
	sellProtectMutated = true,
	sellProtectMergeable = true,

	autoUpgradePads = false,
	autoBuyGarages = false,
	autoBuySeats = false,
	autoRebirth = false,
	autoClaimRewards = true,
	autoClaimIndexMilestones = true,

	dragPerfectShift = true,
	dragTargetAngle = 27.5,
	dragAutoClaim = true,
	dragAutoQueue = false,
	dragQueueMode = "Ranked",
}

local stats = {
	collects = 0,
	merges = 0,
	mergeOk = 0,
	mergeLast = "-",
	sold = 0,
	soldCash = 0,
	scrappedCont = 0,
	shifts = 0,
	claims = 0,
}

local MUT_INCOME_MULT = {
	golden = 3,
	diamond = 10,
	void = 30,
}

local function getCarIncomeRate(carKey)
	if not CarCatalog or not CarCatalog.get then
		return 0
	end
	local baseId, mut = carKey, nil
	if CarMutation and CarMutation.split then
		baseId, mut = CarMutation.split(carKey)
	end
	local ok, info = pcall(CarCatalog.get, baseId or carKey)
	if not ok or type(info) ~= "table" then
		return 0
	end
	local baseInc = tonumber(info.income) or 0
	local mult = mut and MUT_INCOME_MULT[string.lower(mut)] or 1
	return baseInc * mult
end

local function getWeakestTrackRate()
	if Fleet and Fleet.get then
		local ok, f = pcall(Fleet.get)
		if ok and type(f) == "table" then
			return tonumber(f.weakestRate) or 0
		end
	end
	return 0
end

-- Build exact container lookup (all 39 containers)
local EXACT_CONTAINER_LABELS = {}
local LABEL_TO_CONTAINER_ID = {}
if AutoRoll and AutoRoll.rows then
	for _, row in ipairs(AutoRoll.rows) do
		local label = tostring(row.name or row.id)
		if not LABEL_TO_CONTAINER_ID[label] then
			LABEL_TO_CONTAINER_ID[label] = row.id
			table.insert(EXACT_CONTAINER_LABELS, label)
		end
	end
end

local function applyExactContainerFilter(selectedLabels)
	if not AutoRoll or not AutoRoll.rows then
		return 0, 0
	end
	local wantedIds = {}
	for _, label in ipairs(selectedLabels or {}) do
		local id = LABEL_TO_CONTAINER_ID[label]
		if id then
			wantedIds[id] = true
		end
	end
	local enabledCount = 0
	local totalCount = #AutoRoll.rows
	for _, row in ipairs(AutoRoll.rows) do
		local want = wantedIds[row.id] == true
		if want then
			enabledCount += 1
		end
		pcall(AutoRoll.setFilter, row.id, want)
		task.wait(0.025)
	end
	return enabledCount, totalCount
end

local function tryScrapUnwantedContainer()
	if not ScrapContainerRemote or not Inventory or not Inventory.getItems then
		return false
	end
	if Inventory.handsPending and Inventory.handsPending() then
		return false
	end
	-- Read current AutoRoll filter so we only crush containers NOT in the active filter
	local activeFilter = nil
	if AutoRoll and AutoRoll.state and Fusion and Fusion.peek then
		local ok, st = pcall(Fusion.peek, AutoRoll.state)
		if ok and type(st) == "table" and type(st.filter) == "table" then
			activeFilter = st.filter
		end
	end
	if not activeFilter or next(activeFilter) == nil then
		return false
	end

	local ok, items = pcall(Inventory.getItems)
	if not ok or type(items) ~= "table" then
		return false
	end
	for _, item in ipairs(items) do
		if type(item) == "table" and item.kind == "container" and item.uid and item.id then
			if not activeFilter[item.id] then
				local seq = Inventory.nextHandsSeq and Inventory.nextHandsSeq() or 1
				if pcall(function()
					ScrapContainerRemote:FireServer(item.uid, seq)
				end) then
					stats.scrappedCont += 1
					return true
				end
			end
		end
	end
	return false
end

local function getSellThreshold()
	local mult = UNIT_MULT[cfg.sellValueUnit] or 1e3
	return (cfg.sellValueNum or 0) * mult
end

-- Shared teleport-blink lock so Collect / Seats / Garage / Upgrade pads never conflict
local blinkBusy = false
local function isInDragMatch()
	if DragRaceHud and DragRaceHud.snapState then
		local ok, snap = pcall(DragRaceHud.snapState)
		if ok and type(snap) == "string" then
			local phase = string.match(snap, "phase=(%S+)")
			if phase and phase ~= "off" then
				return true
			end
		end
	end
	return false
end

local function getPosOf(inst)
	if not inst then
		return nil
	end
	if inst:IsA("BasePart") then
		return inst.Position
	elseif inst:IsA("Model") then
		local ok, cf = pcall(function()
			return inst:GetPivot()
		end)
		if ok and cf then
			return cf.Position
		end
	end
	return nil
end

local function blinkAndRun(targetPos, actionFn, postWait)
	if blinkBusy or not targetPos or isInDragMatch() then
		return false
	end
	local char = lp.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	if not hrp then
		return false
	end
	blinkBusy = true
	local savedCF = hrp.CFrame
	local ok = false
	pcall(function()
		hrp.CFrame = CFrame.new(targetPos + Vector3.new(0, 3, 0))
		task.wait(0.14)
		ok = actionFn() == true
		task.wait(postWait or 0.22)
		if hrp and hrp.Parent then
			hrp.CFrame = savedCF
		end
	end)
	blinkBusy = false
	return ok
end

local function collectTrackBank(force)
	if blinkBusy then
		return false, "Busy teleporting"
	end
	if not force and isInDragMatch() then
		return false, "Paused during drag match"
	end
	local plot = getMyPlot()
	if not plot then
		return false, "Plot not found"
	end
	local bankBefore = plot:GetAttribute("TrackBank") or 0
	if not force and bankBefore <= 0 then
		return false, "Bank empty"
	end
	local pad = plot:FindFirstChild("CollectPad", true)
	local char = lp.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	if not pad or not pad:IsA("BasePart") or not hrp then
		return false, "CollectPad or character missing"
	end

	blinkBusy = true
	local savedCF = hrp.CFrame
	local collected = false
	pcall(function()
		hrp.CFrame = CFrame.new(pad.Position + Vector3.new(0, 3, 0))
		local deadline = os.clock() + 0.55
		while os.clock() < deadline and isAlive() do
			task.wait(0.05)
			local nowBank = plot:GetAttribute("TrackBank") or 0
			if nowBank < bankBefore * 0.5 or nowBank <= 0 then
				collected = true
				break
			end
		end
		if hrp and hrp.Parent then
			hrp.CFrame = savedCF
		end
	end)
	blinkBusy = false

	if collected then
		stats.collects += 1
		return true, fmtMoney(bankBefore)
	end
	return false, "No server collect confirmation"
end

-- 2. Auto-Roll Family + Rarity Filter
local function applyFamilyRarityFilter(familiesList, raritiesList)
	if not AutoRoll or not AutoRoll.rows then
		return 0, 0
	end
	local famSet = {}
	for _, f in ipairs(familiesList or {}) do
		famSet[string.upper(tostring(f))] = true
	end
	local rarSet = {}
	for _, r in ipairs(raritiesList or {}) do
		rarSet[string.upper(tostring(r))] = true
	end

	local enabledCount = 0
	local totalCount = #AutoRoll.rows
	for _, row in ipairs(AutoRoll.rows) do
		local fam = string.upper(tostring(row.family or ""))
		local rar = string.upper(tostring(row.rarity or ""))
		local want = (famSet[fam] == true) and (rarSet[rar] == true)
		if want then
			enabledCount += 1
		end
		pcall(AutoRoll.setFilter, row.id, want)
		task.wait(0.025)
	end
	return enabledCount, totalCount
end

-- 3. Fixed Auto-Merge directly from Fleet.get().cars + CarMutation
local function getMergeCandidates()
	local candidates = {}
	if not Fleet or not Fleet.get or not CarMutation then
		return candidates
	end
	local ok, f = pcall(Fleet.get)
	if not ok or type(f) ~= "table" or type(f.cars) ~= "table" then
		return candidates
	end
	local minReq = math.clamp(math.floor(cfg.mergeMinCopies), 1, 5)
	for _, car in ipairs(f.cars) do
		local key = car.id
		if type(key) == "string" and key ~= "" then
			local baseId, mut = CarMutation.split(key)
			local isPrem = PremiumCars and PremiumCars.isKey and PremiumCars.isKey(baseId or key)
			local nextMut = CarMutation.next(mut)
			if not isPrem and nextMut ~= nil and (cfg.mergeMutated or mut == nil) then
				local pCount = tonumber(car.p) or 0
				local hCount = tonumber(car.h) or 0
				local tCount = type(car.t) == "table" and #car.t or 0
				local offTrack = pCount + hCount
				local total = offTrack + tCount
				local usable = cfg.mergeIncludeTrack and total or offTrack
				if usable >= minReq then
					local n = math.min(5, usable)
					local fromTrack = math.max(0, n - offTrack)
					table.insert(candidates, {
						key = key,
						n = n,
						fromTrack = fromTrack,
						have = total,
						nextMut = nextMut,
					})
				end
			end
		end
	end
	-- Prioritize 5-copy guaranteed merges first
	table.sort(candidates, function(a, b)
		if a.n ~= b.n then
			return a.n > b.n
		end
		return a.have > b.have
	end)
	return candidates
end

local function tryAutoMergeOnce()
	if not Merge or not Merge.send then
		return false, "Merge module unavailable"
	end
	if Merge.pending and Merge.pending() then
		return false, "Merge already in flight"
	end
	local candidates = getMergeCandidates()
	if #candidates == 0 then
		return false, "No eligible duplicates"
	end
	local c = candidates[1]
	local sentSeq = nil
	local ok = pcall(function()
		sentSeq = Merge.send(c.key, c.n, c.fromTrack, c.have, function(res)
			if type(res) == "table" then
				if res.outcome == "ok" then
					stats.mergeOk += 1
					stats.mergeLast = "OK -> " .. tostring(res.to or c.nextMut)
				elseif res.outcome == "fail" then
					stats.mergeLast = "FAIL (" .. c.key .. ")"
				else
					stats.mergeLast = tostring(res.kind or "deny") .. ": " .. tostring(res.reason or "-")
				end
			end
		end)
	end)
	if ok and sentSeq ~= nil then
		stats.merges += 1
		return true, string.format("%s x%d -> %s", c.key, c.n, c.nextMut)
	end
	return false, "Merge.send returned nil"
end

-- 4. Auto-Sell Parked Cars (ScrapParked + ParkedCars + ParkSell)
local function parseParkedSellable()
	local plot = getMyPlot()
	if not plot then
		return {}, 0
	end
	local parkedStr = tostring(plot:GetAttribute("ParkedCars") or "")
	local sellStr = tostring(plot:GetAttribute("ParkSell") or "")
	if parkedStr == "" or sellStr == "" then
		return {}, 0
	end

	-- Parse ParkSell: "slot:p1/p2/..."
	local pricesBySlot = {}
	for entry in string.gmatch(sellStr, "[^,]+") do
		local slotStr, priceList = string.match(entry, "^(%d+):(.+)$")
		local slot = tonumber(slotStr)
		if slot and priceList then
			local firstPrice = tonumber(string.match(priceList, "^(%d+)"))
			if firstPrice then
				pricesBySlot[slot] = firstPrice
			end
		end
	end

	-- Parse ParkedCars: "slot:count:carId"
	local threshold = getSellThreshold()
	local weakestRate = getWeakestTrackRate()
	local maxIncome = weakestRate * ((cfg.sellWeakestPct or 100) / 100)
	local useIncomeMode = (cfg.sellMode == "Track Weakest Income %")

	local list = {}
	local totalVal = 0
	for entry in string.gmatch(parkedStr, "[^,]+") do
		local slotStr, cntStr, carId = string.match(entry, "^(%d+):(%d+):(.+)$")
		local slot = tonumber(slotStr)
		local cnt = tonumber(cntStr) or 0
		if slot and cnt > 0 and carId and carId ~= "" then
			local price = pricesBySlot[slot] or 0
			local baseId, mut = carId, nil
			if CarMutation and CarMutation.split then
				baseId, mut = CarMutation.split(carId)
			end
			local isPrem = PremiumCars and PremiumCars.isKey and PremiumCars.isKey(baseId or carId)
			local skipMut = cfg.sellProtectMutated and mut ~= nil
			local skipMerge = cfg.sellProtectMergeable and cnt >= 2 and not isPrem
			local matchesThreshold = false
			if useIncomeMode then
				local carInc = getCarIncomeRate(carId)
				matchesThreshold = (weakestRate > 0 and carInc > 0 and carInc < maxIncome)
			else
				matchesThreshold = (price > 0 and price <= threshold)
			end
			if price > 0 and matchesThreshold and not isPrem and not skipMut and not skipMerge then
				table.insert(list, {
					slot = slot,
					carId = carId,
					count = cnt,
					price = price,
				})
				totalVal += price * cnt
			end
		end
	end
	return list, totalVal
end

local localScrapSeq = 50000
local function nextScrapSeq()
	if ParkStack and ParkStack.nextSeq then
		local ok, s = pcall(ParkStack.nextSeq)
		if ok and type(s) == "number" then
			return s
		end
	end
	localScrapSeq = (localScrapSeq % 65000) + 1
	return localScrapSeq
end

local function sellOneParkedCar()
	if not ScrapParkedRemote then
		return false, "ScrapParked remote missing"
	end
	local list = parseParkedSellable()
	if #list == 0 then
		return false, "No parked cars below threshold"
	end
	local item = list[1]
	local ok = pcall(function()
		ScrapParkedRemote:FireServer(item.carId, item.slot, nextScrapSeq())
	end)
	if ok then
		stats.sold += 1
		stats.soldCash += item.price
		return true, string.format("%s (+%s)", item.carId, fmtMoney(item.price))
	end
	return false, "FireServer failed"
end

-- 5. Progression & Claims helpers
local padSeq = 9000
local function tryUpgradePads()
	if not UpgradePadRemote or blinkBusy or isInDragMatch() then
		return
	end
	local plot = getMyPlot()
	if not plot then
		return
	end
	local myRebirth = lp:GetAttribute("RebirthCount") or 0
	local cash = (MoneyMirror and MoneyMirror.get) and select(2, pcall(MoneyMirror.get)) or 0

	local trackReq = plot:GetAttribute("TrackNextRebirthRequired") or 0
	local trackPrice = plot:GetAttribute("TrackNextPrice")
	if typeof(trackPrice) == "number" and trackPrice > 0 and myRebirth >= trackReq and cash >= trackPrice then
		local trackPad = plot:FindFirstChild("FloorUpgradePad", true) or plot:FindFirstChild("FloorUpgrade")
		local pos = getPosOf(trackPad)
		if pos then
			blinkAndRun(pos, function()
				padSeq = (padSeq % 65000) + 1
				UpgradePadRemote:FireServer({ kind = "track", seq = padSeq })
				return true
			end)
			return
		end
	end

	local truckReq = plot:GetAttribute("TruckNextRebirthRequired") or 0
	local truckPrice = plot:GetAttribute("TruckNextPrice")
	if typeof(truckPrice) == "number" and truckPrice > 0 and myRebirth >= truckReq and cash >= truckPrice then
		local truckPad = plot:FindFirstChild("TruckUpgradePad", true) or plot:FindFirstChild("TruckUpgrade")
		local pos = getPosOf(truckPad)
		if pos then
			blinkAndRun(pos, function()
				padSeq = (padSeq % 65000) + 1
				UpgradePadRemote:FireServer({ kind = "truck", seq = padSeq })
				return true
			end)
		end
	end
end

local seatsSeq = 12000
local function tryBuySeats()
	if not SeatsBuyRemote or blinkBusy or isInDragMatch() then
		return false
	end
	local plot = getMyPlot()
	if not plot then
		return false
	end
	local ps = workspace:FindFirstChild("PlotStands")
	local myStands = ps and (ps:FindFirstChild(plot.Name) or ps:FindFirstChild("Plot" .. tostring(plot:GetAttribute("PlotId") or "")))
	if not myStands then
		return false
	end
	local cash = (MoneyMirror and MoneyMirror.get) and select(2, pcall(MoneyMirror.get)) or 0
	local myRebirth = lp:GetAttribute("RebirthCount") or 0
	for _, m in ipairs(myStands:GetChildren()) do
		local sectionId = m:GetAttribute("SectionId")
		local isFree = m:GetAttribute("Free") == true
		local rawPrice = m:GetAttribute("BuyPrice")
		local price = isFree and 0 or (typeof(rawPrice) == "number" and rawPrice or nil)
		local req = m:GetAttribute("BuyRebirthRequired") or 0
		if typeof(sectionId) == "string" and sectionId ~= "" and price ~= nil and myRebirth >= req and cash >= price then
			local anchor = plot:FindFirstChild("SeatsBuyAnchor_" .. sectionId) or m
			local pos = getPosOf(anchor)
			if pos then
				return blinkAndRun(pos, function()
					seatsSeq = (seatsSeq % 65000) + 1
					SeatsBuyRemote:FireServer(sectionId, seatsSeq, price)
					return true
				end, 0.25)
			end
		end
	end
	return false
end

local garageSeq = 14000
local function tryBuyGarage()
	if not GarageBuyRemote or blinkBusy or isInDragMatch() then
		return false
	end
	local plot = getMyPlot()
	if not plot then
		return false
	end
	local nextIdx = (plot:GetAttribute("GarageCount") or 0) + 1
	local nextModel = plot:FindFirstChild("Garage" .. tostring(nextIdx))
	if not nextModel then
		return false
	end
	local price = nextModel:GetAttribute("BuyPrice")
	local req = nextModel:GetAttribute("BuyRebirthRequired") or 0
	local myRebirth = lp:GetAttribute("RebirthCount") or 0
	local cash = (MoneyMirror and MoneyMirror.get) and select(2, pcall(MoneyMirror.get)) or 0
	if typeof(price) == "number" and myRebirth >= req and cash >= price then
		local anchor = plot:FindFirstChild("GarageBuyAnchor") or nextModel
		local pos = getPosOf(anchor)
		if pos then
			return blinkAndRun(pos, function()
				garageSeq = (garageSeq % 65000) + 1
				GarageBuyRemote:FireServer(nextIdx, garageSeq)
				return true
			end, 0.25)
		end
	end
	return false
end

local function claimAllRewards()
	local claimedAny = false
	if DailyRewards and DailyRewards.claim then
		local claimable = 0
		if Fusion and Fusion.peek and DailyRewards.claimable then
			local ok, val = pcall(Fusion.peek, DailyRewards.claimable)
			if ok and type(val) == "number" then
				claimable = val
			end
		end
		if claimable > 0 and pcall(DailyRewards.claim) then
			stats.claims += 1
			claimedAny = true
		end
	end

	local offlinePending = lp:GetAttribute("OfflinePending") or 0
	if OfflineClaimRemote and offlinePending > 0 then
		if pcall(function()
			OfflineClaimRemote:FireServer()
		end) then
			stats.claims += 1
			claimedAny = true
		end
	end

	if IndexMirror then
		local okSnap, snap = pcall(IndexMirror.get)
		if okSnap and snap then
			-- Collect all individual car cash rewards in Index ("all")
			if IndexMirror.collect and IndexMirror.attention and IndexMirror.claimable then
				local okAtt, att = pcall(IndexMirror.attention, snap)
				local okClm, clm = pcall(IndexMirror.claimable, snap)
				if okAtt and okClm and type(att) == "number" and type(clm) == "number" and (att - clm) > 0 then
					local okCol, res = pcall(IndexMirror.collect, "all")
					if okCol and res ~= nil then
						stats.claims += 1
						claimedAny = true
					end
				end
			end
			-- Claim unlocked Index milestones & completed families (LuckIndex boost)
			if cfg.autoClaimIndexMilestones and IndexMirror.claimable and IndexMirror.claim then
				local claiming = IndexMirror.isClaiming and select(2, pcall(IndexMirror.isClaiming))
				if not claiming then
					local ok2, cnt = pcall(IndexMirror.claimable, snap)
					if ok2 and type(cnt) == "number" and cnt > 0 then
						if pcall(IndexMirror.claim) then
							stats.claims += 1
							claimedAny = true
						end
					end
				end
			end
		end
	end

	if cfg.dragAutoClaim and DragRewardsClaim and DragRewardsClaim.claim then
		pcall(DragRewardsClaim.claim, "daily")
	end

	return claimedAny
end

-- Build WindUI Window
local Window = WindUI:CreateWindow({
	Title = "Roll for Cars AIO",
	Icon = "car",
	Author = "All-in-One Automation v3",
	Folder = "RollForCarsAIO",
	Size = UDim2.fromOffset(640, 500),
	Theme = "Dark",
	Transparent = true,
	Resizable = true,
	ToggleKey = Enum.KeyCode.RightControl,
})

onCleanup(function()
	alive = false
	for _, c in ipairs(connections) do
		pcall(function()
			c:Disconnect()
		end)
	end
	for _, fn in ipairs(cleanups) do
		pcall(fn)
	end
	pcall(function()
		Window:Destroy()
	end)
end)

-- ============================================================
-- TAB 1: FARM & CASH
-- ============================================================
local TabFarm = Window:Tab({
	Title = "Farm & Cash",
	Icon = "banknote",
})

local StatsParagraph = TabFarm:Paragraph({
	Title = "Plot Live Status",
	Desc = "Loading plot data...",
})

TabFarm:Toggle({
	Title = "Auto-Collect TrackBank",
	Desc = "Blinks onto CollectPad when TrackBank > 0 (pauses during Drag Races)",
	Value = cfg.autoCollect,
	Callback = function(v)
		cfg.autoCollect = v
	end,
})

TabFarm:Slider({
	Title = "Collect Interval (s)",
	Desc = "How often to collect accumulated TrackBank",
	Value = { Min = 2, Max = 30, Default = cfg.collectInterval },
	Step = 1,
	Callback = function(v)
		cfg.collectInterval = v
	end,
})

TabFarm:Button({
	Title = "Collect TrackBank Now",
	Callback = function()
		local ok, msg = collectTrackBank(true)
		WindUI:Notify({
			Title = "TrackBank",
			Content = ok and ("Collected " .. msg) or ("Skipped: " .. msg),
			Duration = 2.5,
			Icon = "banknote",
		})
	end,
})

TabFarm:Toggle({
	Title = "Anti-AFK",
	Desc = "Prevents 20-minute idle disconnect",
	Value = cfg.antiAfk,
	Callback = function(v)
		cfg.antiAfk = v
	end,
})

-- ============================================================
-- TAB 2: AUTO-ROLL & CONTAINER FILTER
-- ============================================================
local TabRoll = Window:Tab({
	Title = "Auto-Roll",
	Icon = "dices",
})

local function getAutoRollState()
	if AutoRoll and AutoRoll.state and Fusion and Fusion.peek then
		local ok, st = pcall(Fusion.peek, AutoRoll.state)
		if ok and type(st) == "table" then
			return st
		end
	end
	return {
		roll = lp:GetAttribute("AutoRollOn") == true,
		buy = lp:GetAttribute("AutoRollBuy") == true,
		wait = false,
		placeContainers = false,
		open = lp:GetAttribute("AutoRollOpen") == true,
		placeCars = lp:GetAttribute("AutoRollPlaceCars") == true,
	}
end

local initRoll = getAutoRollState()

local function setRollToggle(key, val)
	if AutoRoll and AutoRoll.set then
		pcall(AutoRoll.set, key, val)
	end
end

local TRoll = TabRoll:Toggle({
	Title = "Master Auto-Roll",
	Value = initRoll.roll,
	Callback = function(v)
		setRollToggle("roll", v)
	end,
})

local TBuy = TabRoll:Toggle({
	Title = "Auto-Buy Containers",
	Value = initRoll.buy,
	Callback = function(v)
		setRollToggle("buy", v)
	end,
})

local TWait = TabRoll:Toggle({
	Title = "Wait to Afford Buy",
	Value = initRoll.wait,
	Callback = function(v)
		setRollToggle("wait", v)
	end,
})

local TPlaceCont = TabRoll:Toggle({
	Title = "Auto-Place Containers",
	Value = initRoll.placeContainers,
	Callback = function(v)
		setRollToggle("placeContainers", v)
	end,
})

local TOpen = TabRoll:Toggle({
	Title = "Auto-Open Containers",
	Value = initRoll.open,
	Callback = function(v)
		setRollToggle("open", v)
	end,
})

local TPlaceCars = TabRoll:Toggle({
	Title = "Auto-Place Cars",
	Value = initRoll.placeCars,
	Callback = function(v)
		setRollToggle("placeCars", v)
	end,
})

TabRoll:Button({
	Title = "Enable Full Auto-Roll Loop",
	Desc = "Turns on Roll + Buy + Place Containers + Open + Place Cars",
	Callback = function()
		if AutoRoll and AutoRoll.sync then
			pcall(AutoRoll.sync)
		end
		for _, pair in ipairs({
			{ "roll", TRoll },
			{ "buy", TBuy },
			{ "placeContainers", TPlaceCont },
			{ "open", TOpen },
			{ "placeCars", TPlaceCars },
		}) do
			setRollToggle(pair[1], true)
			pcall(function()
				pair[2]:Set(true)
			end)
			task.wait(0.08)
		end
		WindUI:Notify({
			Title = "Auto-Roll",
			Content = "Full Auto-Roll loop enabled!",
			Duration = 3,
			Icon = "dices",
		})
	end,
})

local FamilyDropdown = TabRoll:Dropdown({
	Title = "Container Families (All 11 Types)",
	Desc = "Pick any combination of families (Hypercar, Prototypes, Flagships, Ultimate, etc.)",
	Values = ALL_FAMILIES,
	Value = cfg.selectedFamilies,
	Multi = true,
	AllowNone = true,
	Callback = function(selected)
		if type(selected) == "table" then
			cfg.selectedFamilies = selected
		end
	end,
})

local RarityDropdown = TabRoll:Dropdown({
	Title = "Container Rarities",
	Desc = "Only buy selected rarities within the selected families",
	Values = ALL_RARITIES,
	Value = cfg.selectedRarities,
	Multi = true,
	AllowNone = true,
	Callback = function(selected)
		if type(selected) == "table" then
			cfg.selectedRarities = selected
		end
	end,
})

TabRoll:Button({
	Title = "Apply Family + Rarity Filter",
	Desc = "Updates the game's Auto-Buy container filter with your selections above",
	Callback = function()
		task.spawn(function()
			local en, tot = applyFamilyRarityFilter(cfg.selectedFamilies, cfg.selectedRarities)
			WindUI:Notify({
				Title = "Container Filter Applied",
				Content = string.format("Enabled %d / %d containers", en, tot),
				Duration = 3,
				Icon = "filter",
			})
		end)
	end,
})

TabRoll:Dropdown({
	Title = "Exact Containers (All 39 Individual)",
	Desc = "Pick exact individual containers (searchable) instead of Family x Rarity",
	Values = #EXACT_CONTAINER_LABELS > 0 and EXACT_CONTAINER_LABELS or { "No containers loaded" },
	Multi = true,
	AllowNone = true,
	SearchBarEnabled = true,
	Callback = function(selected)
		if type(selected) == "table" then
			cfg.selectedExactContainers = selected
		end
	end,
})

TabRoll:Button({
	Title = "Apply Exact Container Filter",
	Desc = "Enables ONLY the exact individual containers selected above",
	Callback = function()
		task.spawn(function()
			local en, tot = applyExactContainerFilter(cfg.selectedExactContainers)
			WindUI:Notify({
				Title = "Exact Filter Applied",
				Content = string.format("Enabled %d / %d exact containers", en, tot),
				Duration = 3,
				Icon = "filter",
			})
		end)
	end,
})

TabRoll:Toggle({
	Title = "Auto-Scrap Unwanted Containers",
	Desc = "Automatically crushes held containers NOT in your active Auto-Buy filter",
	Value = cfg.autoScrapContainers,
	Callback = function(v)
		cfg.autoScrapContainers = v
	end,
})

TabRoll:Dropdown({
	Title = "Quick Filter Presets",
	Desc = "One-click preset for common family/tier setups",
	Values = {
		"Select Preset...",
		"Endgame Only (Prototypes + Flagships + TrackKings + Ultimate)",
		"Hypercar & Above (Hypercar + Prototypes + Flagships + TrackKings + Ultimate)",
		"Exotic & Above (Legendary + Mythic)",
		"All 11 Families (All Rarities)",
		"Clear All Filters",
	},
	Value = "Select Preset...",
	Callback = function(preset)
		if preset == "Select Preset..." then
			return
		end
		local fams, rars = {}, {}
		if preset == "Endgame Only (Prototypes + Flagships + TrackKings + Ultimate)" then
			fams = { "PROTOTYPES", "FLAGSHIPS", "TRACKKINGS", "ULTIMATE" }
			rars = ALL_RARITIES
		elseif preset == "Hypercar & Above (Hypercar + Prototypes + Flagships + TrackKings + Ultimate)" then
			fams = { "HYPERCAR", "PROTOTYPES", "FLAGSHIPS", "TRACKKINGS", "ULTIMATE" }
			rars = { "EPIC", "LEGENDARY", "MYTHIC" }
		elseif preset == "Exotic & Above (Legendary + Mythic)" then
			fams = { "EXOTIC", "HYPERCAR", "PROTOTYPES", "FLAGSHIPS", "TRACKKINGS", "ULTIMATE" }
			rars = { "LEGENDARY", "MYTHIC" }
		elseif preset == "All 11 Families (All Rarities)" then
			fams = ALL_FAMILIES
			rars = ALL_RARITIES
		elseif preset == "Clear All Filters" then
			fams = {}
			rars = {}
		end
		cfg.selectedFamilies = fams
		cfg.selectedRarities = rars
		pcall(function()
			FamilyDropdown:Select(fams)
			RarityDropdown:Select(rars)
		end)
		task.spawn(function()
			local en, tot = applyFamilyRarityFilter(fams, rars)
			WindUI:Notify({
				Title = "Preset Applied",
				Content = string.format("Enabled %d / %d containers", en, tot),
				Duration = 3,
				Icon = "filter",
			})
		end)
	end,
})

-- ============================================================
-- TAB 3: FLEET, MERGE & AUTO-SELL
-- ============================================================
local TabFleet = Window:Tab({
	Title = "Fleet, Merge & Sell",
	Icon = "sparkles",
})

local FleetParagraph = TabFleet:Paragraph({
	Title = "Fleet / Merge / Sell Status",
	Desc = "Scanning fleet...",
})

TabFleet:Toggle({
	Title = "Auto-Equip Best (Smart)",
	Desc = "Equips best cars onto track whenever a better car is available (bestGain > 0)",
	Value = cfg.autoEquipBest,
	Callback = function(v)
		cfg.autoEquipBest = v
	end,
})

TabFleet:Button({
	Title = "Equip Best Now",
	Callback = function()
		if Fleet and Fleet.equipBest then
			pcall(Fleet.equipBest)
			WindUI:Notify({
				Title = "Fleet",
				Content = "Equipped best cars onto track!",
				Duration = 2.5,
				Icon = "sparkles",
			})
		end
	end,
})

TabFleet:Toggle({
	Title = "Auto-Merge Duplicates (Fixed)",
	Desc = "Merges directly from Fleet into Golden (3x), Diamond (10x), Void (30x)",
	Value = cfg.autoMerge,
	Callback = function(v)
		cfg.autoMerge = v
	end,
})

TabFleet:Slider({
	Title = "Min Copies for Merge",
	Desc = "5 copies = 100% guaranteed success (20% per copy)",
	Value = { Min = 1, Max = 5, Default = cfg.mergeMinCopies },
	Step = 1,
	Callback = function(v)
		cfg.mergeMinCopies = v
	end,
})

TabFleet:Toggle({
	Title = "Merge Mutated Tiers (Golden -> Diamond -> Void)",
	Value = cfg.mergeMutated,
	Callback = function(v)
		cfg.mergeMutated = v
	end,
})

TabFleet:Toggle({
	Title = "Allow Pulling Cars From Track to Merge",
	Desc = "Off = only merges parked/hand cars so track income never dips",
	Value = cfg.mergeIncludeTrack,
	Callback = function(v)
		cfg.mergeIncludeTrack = v
	end,
})

TabFleet:Button({
	Title = "Merge One Stack Now",
	Callback = function()
		local ok, msg = tryAutoMergeOnce()
		WindUI:Notify({
			Title = "Merge Machine",
			Content = ok and ("Merging " .. msg) or ("Skipped: " .. msg),
			Duration = 3,
			Icon = "sparkles",
		})
	end,
})

TabFleet:Toggle({
	Title = "Auto-Sell Parked Cars",
	Desc = "Automatically scraps parked cars below your selected threshold mode",
	Value = cfg.autoSell,
	Callback = function(v)
		cfg.autoSell = v
	end,
})

TabFleet:Dropdown({
	Title = "Auto-Sell Mode",
	Desc = "Fixed Sell Value OR Auto-Scaling % of your weakest track car's income/s",
	Values = { "Fixed Sell Value", "Track Weakest Income %" },
	Value = cfg.sellMode,
	Callback = function(v)
		cfg.sellMode = v
	end,
})

TabFleet:Slider({
	Title = "Fixed Sell Value Threshold",
	Desc = "Used in 'Fixed Sell Value' mode (combined with Unit below)",
	Value = { Min = 1, Max = 999, Default = cfg.sellValueNum },
	Step = 1,
	Callback = function(v)
		cfg.sellValueNum = v
	end,
})

TabFleet:Dropdown({
	Title = "Fixed Sell Value Unit",
	Values = { "K ($1,000)", "M ($1,000,000)", "B ($1,000,000,000)" },
	Value = cfg.sellValueUnit,
	Callback = function(v)
		cfg.sellValueUnit = v
	end,
})

TabFleet:Slider({
	Title = "Weakest Track Car Income %",
	Desc = "Used in 'Track Weakest Income %' mode (100% = sell anything weaker than track)",
	Value = { Min = 10, Max = 150, Default = cfg.sellWeakestPct },
	Step = 5,
	Callback = function(v)
		cfg.sellWeakestPct = v
	end,
})

TabFleet:Toggle({
	Title = "Protect Mutated Cars (Golden/Diamond/Void)",
	Value = cfg.sellProtectMutated,
	Callback = function(v)
		cfg.sellProtectMutated = v
	end,
})

TabFleet:Toggle({
	Title = "Protect Mergeable Stacks (2+ copies)",
	Desc = "Keeps duplicate stacks in parking so Auto-Merge can upgrade them",
	Value = cfg.sellProtectMergeable,
	Callback = function(v)
		cfg.sellProtectMergeable = v
	end,
})

TabFleet:Button({
	Title = "Sell Eligible Parked Cars Now (Up to 20)",
	Callback = function()
		task.spawn(function()
			local count = 0
			for _ = 1, 20 do
				local ok = sellOneParkedCar()
				if not ok then
					break
				end
				count += 1
				task.wait(0.18)
			end
			WindUI:Notify({
				Title = "Auto-Sell",
				Content = count > 0 and ("Sold " .. count .. " parked car(s)!") or "No eligible cars below threshold.",
				Duration = 2.5,
				Icon = "trash-2",
			})
		end)
	end,
})

-- ============================================================
-- TAB 4: UPGRADES & CLAIMS
-- ============================================================
local TabProg = Window:Tab({
	Title = "Upgrades & Claims",
	Icon = "arrow-up-circle",
})

TabProg:Toggle({
	Title = "Auto-Upgrade Track & Truck",
	Desc = "Automatically buys Track & Truck upgrades when unlocked & affordable",
	Value = cfg.autoUpgradePads,
	Callback = function(v)
		cfg.autoUpgradePads = v
	end,
})

TabProg:Toggle({
	Title = "Auto-Buy Garages",
	Desc = "Automatically unlocks next garage slot when affordable",
	Value = cfg.autoBuyGarages,
	Callback = function(v)
		cfg.autoBuyGarages = v
	end,
})

TabProg:Toggle({
	Title = "Auto-Buy Seats",
	Desc = "Automatically buys audience seat upgrades for income multiplier",
	Value = cfg.autoBuySeats,
	Callback = function(v)
		cfg.autoBuySeats = v
	end,
})

TabProg:Toggle({
	Title = "Auto-Rebirth (Resets Cash!)",
	Desc = "Automatically rebirths as soon as MoneyMirror >= next rebirth price",
	Value = cfg.autoRebirth,
	Callback = function(v)
		cfg.autoRebirth = v
	end,
})

TabProg:Button({
	Title = "Rebirth Now",
	Desc = "Immediately attempt Rebirth if you can afford the next tier",
	Callback = function()
		if not RebirthClient or not RebirthClient.get or not RebirthClient.buy then
			return
		end
		local ok, info = pcall(RebirthClient.get)
		local cash = (MoneyMirror and MoneyMirror.get) and select(2, pcall(MoneyMirror.get)) or 0
		if ok and type(info) == "table" and info.next and info.next.price then
			if cash >= info.next.price then
				pcall(RebirthClient.buy)
				WindUI:Notify({
					Title = "Rebirth",
					Content = string.format("Rebirthing to %d (cost %s)!", info.next.count or 0, fmtMoney(info.next.price)),
					Duration = 3,
					Icon = "arrow-up-circle",
				})
			else
				WindUI:Notify({
					Title = "Rebirth",
					Content = string.format("Need %s (have %s)", fmtMoney(info.next.price), fmtMoney(cash)),
					Duration = 3,
					Icon = "arrow-up-circle",
				})
			end
		end
	end,
})

TabProg:Toggle({
	Title = "Auto-Claim Rewards",
	Desc = "Automatically claims Daily, Offline, Index cash, and Drag rewards",
	Value = cfg.autoClaimRewards,
	Callback = function(v)
		cfg.autoClaimRewards = v
	end,
})

TabProg:Toggle({
	Title = "Auto-Claim Index Milestones (Luck Boost)",
	Desc = "Automatically claims unlocked Index milestones & family completions for LuckIndex",
	Value = cfg.autoClaimIndexMilestones,
	Callback = function(v)
		cfg.autoClaimIndexMilestones = v
	end,
})

TabProg:Button({
	Title = "Claim All Rewards Now",
	Callback = function()
		local any = claimAllRewards()
		WindUI:Notify({
			Title = "Rewards",
			Content = any and "Claimed available rewards!" or "No pending rewards to claim.",
			Duration = 2.5,
			Icon = "gift",
		})
	end,
})

-- ============================================================
-- TAB 5: DRAG RACING
-- ============================================================
local TabDrag = Window:Tab({
	Title = "Drag Racing",
	Icon = "flag",
})

local DragStatusParagraph = TabDrag:Paragraph({
	Title = "Drag HUD Monitor",
	Desc = "Idle (not in a drag match)",
})

TabDrag:Toggle({
	Title = "Perfect-Shift Assistant (Dead-Center)",
	Desc = "Fires GEAR shift at the exact middle of the PERFECT bar (27.5 deg, d=0.00s)",
	Value = cfg.dragPerfectShift,
	Callback = function(v)
		cfg.dragPerfectShift = v
	end,
})

TabDrag:Slider({
	Title = "Target Needle Angle (deg)",
	Desc = "PERFECT bar is 17 to 38 deg; 27.5 deg is exact dead-center (0 penalty)",
	Value = { Min = 17, Max = 38, Default = cfg.dragTargetAngle },
	Step = 0.5,
	Callback = function(v)
		cfg.dragTargetAngle = v
	end,
})

TabDrag:Toggle({
	Title = "Auto-Queue Drag Races",
	Desc = "Automatically opens Drag matchmaking when idle (pair with Perfect-Shift)",
	Value = cfg.dragAutoQueue,
	Callback = function(v)
		cfg.dragAutoQueue = v
	end,
})

TabDrag:Dropdown({
	Title = "Drag Queue Mode",
	Values = { "Ranked", "Practice" },
	Value = cfg.dragQueueMode,
	Callback = function(v)
		cfg.dragQueueMode = v
	end,
})

TabDrag:Toggle({
	Title = "Auto-Claim Drag Rewards",
	Desc = "Claims daily Drag Racing rewards automatically",
	Value = cfg.dragAutoClaim,
	Callback = function(v)
		cfg.dragAutoClaim = v
	end,
})

-- ============================================================
-- BACKGROUND LOOPS & LISTENERS
-- ============================================================

connect(lp.Idled, function()
	if cfg.antiAfk then
		pcall(function()
			VirtualUser:CaptureController()
			VirtualUser:ClickButton2(Vector2.new())
		end)
	end
end)

-- Drag Racing RenderStepped Perfect-Shift watcher
-- Dial mapping: -0.3s (1st green) = -5 deg, 0.0s (dead-center PERFECT) = 27.5 deg, +0.3s (2nd green) = 60 deg
local lastShiftedKey = ""
connect(RunService.RenderStepped, function()
	if not cfg.dragPerfectShift or not DragRaceHud or not DragRaceHud.snapState then
		return
	end
	local ok, snap = pcall(DragRaceHud.snapState)
	if not ok or type(snap) ~= "string" then
		return
	end
	local phase = string.match(snap, "phase=(%S+)")
	if phase ~= "run" then
		lastShiftedKey = ""
		return
	end
	local zone = string.match(snap, "zone=(%S+)")
	local needle = tonumber(string.match(snap, "needle=([%-%d%.]+)"))
	local round = string.match(snap, "round=(%S+)") or "0"
	local gear = string.match(snap, "gear=(%S+)") or "0"
	local key = round .. ":" .. gear

	if zone == "true" and needle and needle >= (cfg.dragTargetAngle or 27.5) and needle <= 58 and key ~= lastShiftedKey then
		lastShiftedKey = key
		pcall(DragRaceHud.knob, "tap")
		stats.shifts += 1
	end
end)

-- Loop 1: Auto-Collect TrackBank
task.spawn(function()
	while isAlive() do
		if cfg.autoCollect then
			pcall(collectTrackBank, false)
		end
		task.wait(math.max(2, cfg.collectInterval))
	end
end)

-- Loop 2: Smart Auto-Equip Best
task.spawn(function()
	while isAlive() do
		if cfg.autoEquipBest and Fleet and Fleet.equipBest then
			local shouldEquip = true
			if cfg.equipBestSmartOnly and Fleet.get then
				local ok, f = pcall(Fleet.get)
				if ok and type(f) == "table" then
					shouldEquip = (tonumber(f.bestGain) or 0) > 0
				end
			end
			if shouldEquip then
				pcall(Fleet.equipBest)
			end
		end
		task.wait(math.max(4, cfg.equipBestInterval))
	end
end)

-- Loop 3: Auto-Merge, Auto-Sell & Auto-Scrap Containers (responsive 1.2s loop)
task.spawn(function()
	while isAlive() do
		if cfg.autoMerge then
			pcall(tryAutoMergeOnce)
		end
		if cfg.autoSell then
			pcall(sellOneParkedCar)
		end
		if cfg.autoScrapContainers then
			pcall(tryScrapUnwantedContainer)
		end
		task.wait(1.2)
	end
end)

-- Loop 4: Upgrades, Rebirth, Claims, Drag Auto-Queue (every 3s)
task.spawn(function()
	while isAlive() do
		if cfg.autoUpgradePads then
			pcall(tryUpgradePads)
		end
		if cfg.autoBuyGarages then
			pcall(tryBuyGarage)
		end
		if cfg.autoBuySeats then
			pcall(tryBuySeats)
		end
		if cfg.autoRebirth and RebirthClient and RebirthClient.get and RebirthClient.buy then
			local inflight = RebirthClient.isInflight and select(2, pcall(RebirthClient.isInflight))
			if not inflight then
				local ok, info = pcall(RebirthClient.get)
				local cash = (MoneyMirror and MoneyMirror.get) and select(2, pcall(MoneyMirror.get)) or 0
				if ok and type(info) == "table" and info.enabled and info.next and info.next.price and cash >= info.next.price then
					pcall(RebirthClient.buy)
				end
			end
		end
		if cfg.autoClaimRewards then
			pcall(claimAllRewards)
		end
		if cfg.dragAutoQueue and DragRoom and not isInDragMatch() then
			local busy = DragRoom.busy and select(2, pcall(DragRoom.busy))
			local openWin = DragRoom.windowOpen and select(2, pcall(DragRoom.windowOpen))
			if not busy and not openWin then
				if cfg.dragQueueMode == "Practice" and DragRoom.practice then
					pcall(DragRoom.practice)
				elseif DragRoom.open then
					pcall(DragRoom.open)
				end
			end
		end
		task.wait(3)
	end
end)

-- Loop 5: Live HUD Status Paragraphs (every 2s)
task.spawn(function()
	while isAlive() do
		local plot = getMyPlot()
		if plot then
			local bank = plot:GetAttribute("TrackBank") or 0
			local inc = plot:GetAttribute("TrackIncome") or 0
			local garages = plot:GetAttribute("GarageCount") or 0
			local seatsMult = plot:GetAttribute("SeatsMult") or 1
			local rebirth = lp:GetAttribute("RebirthCount") or 0
			local trackLvl = plot:GetAttribute("TrackLevel") or 0
			local truckLvl = plot:GetAttribute("TruckLevel") or 0
			local grpBank = plot:GetAttribute("GroupRewardBank") or 0
			local grpMem = plot:GetAttribute("GroupRewardMember") == true

			pcall(function()
				StatsParagraph:SetDesc(
					string.format(
						"Cash: %s | Income: %s/s | Bank: %s\nTrack Lv.%d | Truck Lv.%d | Garages: %d | Seats: %.2fx | Rebirth: %d\nGroup Bank: %s (%s)\nSession — Collects: %d | Merges: %d (%d ok) | Sold: %d (%s)",
						getLeaderMoney(),
						fmtMoney(inc),
						fmtMoney(bank),
						trackLvl,
						truckLvl,
						garages,
						seatsMult,
						rebirth,
						fmtMoney(grpBank),
						grpMem and "Member" or "Join group to claim!",
						stats.collects,
						stats.merges,
						stats.mergeOk,
						stats.sold,
						fmtMoney(stats.soldCash)
					)
				)
			end)
		end

		local cands = getMergeCandidates()
		local sellList, sellTotal = parseParkedSellable()
		local bestGain = 0
		local weakestRate = getWeakestTrackRate()
		if Fleet and Fleet.get then
			local ok, f = pcall(Fleet.get)
			if ok and type(f) == "table" then
				bestGain = tonumber(f.bestGain) or 0
			end
		end
		local sellRuleText = if cfg.sellMode == "Track Weakest Income %"
			then string.format("< %d%% of weakest (%s/s)", cfg.sellWeakestPct, fmtMoney(weakestRate * (cfg.sellWeakestPct / 100)))
			else string.format("<= %s", fmtMoney(getSellThreshold()))
		pcall(function()
			FleetParagraph:SetDesc(
				string.format(
					"EquipBest Potential Gain: +%s/s | Weakest Track Car: %s/s\nMergeable Stacks (>=%d copies): %d | Last Merge: %s\nSellable Parked (%s): %d slot(s) (~%s) | Crushed Cont: %d",
					fmtMoney(bestGain),
					fmtMoney(weakestRate),
					cfg.mergeMinCopies,
					#cands,
					stats.mergeLast,
					sellRuleText,
					#sellList,
					fmtMoney(sellTotal),
					stats.scrappedCont
				)
			)
		end)

		if DragRaceHud and DragRaceHud.snapState then
			local ok, snap = pcall(DragRaceHud.snapState)
			if ok and type(snap) == "string" then
				local phase = string.match(snap, "phase=(%S+)") or "off"
				local round = string.match(snap, "round=(%S+)") or "-"
				local gear = string.match(snap, "gear=(%S+)") or "-"
				local zone = string.match(snap, "zone=(%S+)") or "false"
				local grade = string.match(snap, "grade=(%S+)") or "-"
				local score = string.match(snap, "score=(%S+)") or "0:0"
				pcall(function()
					DragStatusParagraph:SetDesc(
						string.format(
							"Phase: %s | Round: %s | Gear: %s | Green Zone: %s\nLast Grade: %s | Score: %s | Auto Shifts: %d",
							phase,
							round,
							gear,
							zone,
							grade,
							score,
							stats.shifts
						)
					)
				end)
			end
		end

		task.wait(2)
	end
end)

WindUI:Notify({
	Title = "Roll for Cars AIO v3",
	Content = "Loaded! Press RightControl to toggle menu.",
	Duration = 4,
	Icon = "car",
})
