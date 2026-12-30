local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")
local HttpService = game:GetService("HttpService")
local dewa = { log = {}, rejoining = false, schemaVersion = 2, logLimit = 80, rateBackoff = 0, rateHits = 0, lastLog = "", lastLogCount = 0 }

local env = (getgenv and getgenv()) or _G
if env.KostAuto then env.KostAuto.stop() end

local LocalPlayer = Players.LocalPlayer
local Request = ReplicatedStorage:WaitForChild("KostRequest", 10)
local Changed = ReplicatedStorage:WaitForChild("KostChanged", 10)
assert(Request and Changed, "remote Kost tidak ada (salah game/versi)")

local ITEMS = { "Kasur", "Lemari", "Meja", "Pendingin", "Mandi", "Interior", "Eksterior" }
local function T(id, en) return { id = id, en = en } end

local FEATURES = {
	{ "Maling", T("Tangkap maling", "Catch thief"), T("prioritas tertinggi, menahan aksi lain", "top priority, holds other actions") },
	{ "Tur", T("Layani tur", "Serve tours"), T("begitu tamu siap", "as soon as the guest is ready") },
	{ "Perbaikan", T("Perbaiki kamar", "Repair rooms"), T("semua jenis kerusakan", "every kind of damage") },
	{ "Sewa", T("Tagih sewa", "Collect rent"), T("tagih lalu terima uang", "bill, then take the money") },
	{ "Pelamar", T("Terima / tolak pelamar", "Accept / reject applicants"), T("periksa kartu + tanya cerita", "check the card + ask their story") },
	{ "PindahMasuk", T("Pindah masuk", "Move in"), T("penghuni yang baru diterima", "newly accepted tenants") },
	{ "Nongkrong", T("Gabung nongkrong", "Join hangouts"), T("kumpul penghuni", "tenant gatherings") },
	{ "Paket", T("Antar paket", "Deliver packages"), T("ambil lalu antar", "pick up, then deliver") },
	{ "Sampah", T("Buang sampah", "Take out trash"), T("angkut tong ke bak", "carry bins to the dumpster") },
	{ "Bersih", T("Bersihkan kotoran", "Clean messes"), T("slot yang kotor", "dirty spots") },
	{ "Bangun", T("Bangun kamar", "Build rooms"), T("satu per satu sampai jadi", "one at a time until finished") },
	{ "Fasilitas", T("Beli fasilitas", "Buy facilities"), T("yang belum dimiliki", "the ones you don't own") },
	{ "Petak", T("Upgrade petak utama", "Upgrade main plot"), T("parkir, taman, laundry", "parking, garden, laundry") },
}
local CATEGORIES = {
	{ "bangun", T("Bangun kamar", "Build rooms"), "Bangun" },
	{ "fasilitas", T("Beli fasilitas", "Buy facilities"), "Fasilitas" },
	{ "petak", T("Upgrade petak", "Upgrade plot"), "Petak" },
}
local FACILITIES = { "CCTV", "Wifi", "Dapur", "Jemuran", "KamarMandi", "Lift" }
local LOT_FIELDS = { "Parking", "Garden", "Laundry" }
local REPAIR_FIRST = 0.5
local REPAIR_LIMIT = 8
local CALL_TIMEOUT = 6
local BACKOFF = { 0.1, 0.3, 1, 3 }
local BUY_BACKOFF = { 0.25, 0.8, 120 }
local DATA_FILE, CONFIG_FILE = "KostAutoDewaData.json", "KostAutoDewaConfig.json"
local OLD_DATA_FILES = { "KostAutoData.json", "KostAuto3.json", "KostAuto4.json" }
local CITY_CODES = { Malang = "MLG", Palembang = "PLB", Jakarta = "JKT", Semarang = "SMG", Surabaya = "SBY" }
local FOREIGN_CODES = { BDG = true }

local data = {
	flags = {},
	upgradeItems = {},
	opts = { reserve = 0, target = 99, room = 0, move = 2, repairWait = REPAIR_FIRST, gap = 0,
		antiAfk = true, autoRejoin = true, autoRetry = true, autoSpot = true, roiSort = true,
		maxUpgradesPerCycle = 8, strictPelamar = true, hudBadge = true,
		autoUpgrade = true, pelamarSafe = false, lang = "id", bx = 12, by = 120,
		joy = false, joySize = 140, joyX = 30, joyY = 30, jumpPad = false, jumpSize = 80, jumpX = 30, jumpY = 40, padAlpha = 0.35,
		speedOn = false, speed = 32, powerOn = false, power = 80, infJump = true, noclip = false,
		fovOn = false, fov = 80, bright = false },
	spotsRel = {},
	prices = {},
	codes = {},
	stories = { ["saya belum pernah ngekost. yang lama enak kok."] = true },
}
for _, f in ipairs(FEATURES) do data.flags[f[1]] = true end
for _, item in ipairs(ITEMS) do data.upgradeItems[item] = true end
dewa.presets = {
	safe = {
		flags = { Maling = true, Tur = true, Perbaikan = true, Sewa = true, Pelamar = true, PindahMasuk = true,
			Nongkrong = true, Paket = true, Sampah = true, Bersih = true, Bangun = false, Fasilitas = false, Petak = false },
		opts = { gap = 0.08, reserve = 500000, target = 10, maxUpgradesPerCycle = 2, autoUpgrade = false,
			pelamarSafe = true, strictPelamar = true, roiSort = true, autoRetry = true, autoSpot = true, autoRejoin = true, hudBadge = true },
	},
	rich = {
		flags = { Maling = true, Tur = true, Perbaikan = true, Sewa = true, Pelamar = true, PindahMasuk = true,
			Nongkrong = true, Paket = true, Sampah = true, Bersih = true, Bangun = true, Fasilitas = true, Petak = false },
		opts = { gap = 0.02, reserve = 250000, target = 20, maxUpgradesPerCycle = 4, autoUpgrade = true,
			pelamarSafe = false, strictPelamar = true, roiSort = true, autoRetry = true, autoSpot = true, autoRejoin = true, hudBadge = true },
	},
	god = {
		flags = { Maling = true, Tur = true, Perbaikan = true, Sewa = true, Pelamar = true, PindahMasuk = true,
			Nongkrong = true, Paket = true, Sampah = true, Bersih = true, Bangun = true, Fasilitas = true, Petak = true },
		opts = { gap = 0, reserve = 0, target = 99, maxUpgradesPerCycle = 8, autoUpgrade = true,
			pelamarSafe = false, strictPelamar = true, roiSort = true, autoRetry = true, autoSpot = true, autoRejoin = true, hudBadge = true },
		allItems = true,
	},
}
for key, price in pairs({
	["petak:Parking@2"] = 5000000, ["petak:Parking@3"] = 12000000, ["petak:Garden@2"] = 18998000,
	["petak:Laundry@2"] = 10000000, ["fas:Lift"] = 18000000,
	["Kasur@1"] = 200000, ["Lemari@0"] = 150000, ["Lemari@1"] = 700000, ["Meja@0"] = 150000, ["Meja@1"] = 700000,
	["Pendingin@0"] = 200000, ["Pendingin@1"] = 1800000, ["Mandi@0"] = 900000, ["Mandi@1"] = 3500000,
	["Interior@0"] = 300000, ["Interior@1"] = 1500000, ["Eksterior@0"] = 800000, ["Eksterior@1"] = 3000000,
}) do data.prices[key] = price end
local running, paused, catching = true, false, false
local state = { rooms = {}, lots = {}, facilities = {}, works = {}, ready = false, version = -1 }
local connections, fails, jobs, repeats = {}, {}, {}, {}, {}
local pending, moveQueue, joined = nil, {}, {}
local repairing = nil
local dirty, wake = true, false
local statusText = T("Menunggu data: lakukan 1 aksi di game", "Waiting for data: do 1 action in the game")
local session = {
	done = 0, income = 0, cash = nil, startedAt = os.clock(),
	caught = 0, accepted = 0, rejected = 0, wrong = 0,
	repaired = 0, collected = 0, bought = 0, upgraded = 0,
	cycles = 0, autoSpots = 0,
}

local function L(id, en)
	if data.opts.lang == "en" then return en end
	return id
end

local function tr(value)
	if type(value) == "table" and value.id then return L(value.id, value.en) end
	return tostring(value)
end

local GAME_WORDS = {
	Kasur = T("Kasur", "Bed"), Lemari = T("Lemari", "Wardrobe"), Meja = T("Meja", "Desk"),
	Pendingin = T("Pendingin", "Cooler"), Mandi = T("Mandi", "Bath"), Interior = T("Interior", "Interior"),
	Eksterior = T("Eksterior", "Exterior"), Dapur = T("Dapur", "Kitchen"), Jemuran = T("Jemuran", "Drying area"),
	KamarMandi = T("Kamar mandi", "Bathroom"), Lift = T("Lift", "Elevator"), Parking = T("Parkir", "Parking"),
	Garden = T("Taman", "Garden"), Laundry = T("Laundry", "Laundry"),
	["Korslet"] = T("Korslet", "Short circuit"), ["Pipa bocor"] = T("Pipa bocor", "Leaking pipe"),
	["Lampu putus"] = T("Lampu putus", "Burnt-out bulb"), ["Kunci macet"] = T("Kunci macet", "Jammed lock"),
	["Dipan copot"] = T("Dipan copot", "Broken bed frame"), ["Ada kecoa"] = T("Ada kecoa", "Cockroaches"),
	["Selebgram"] = T("Selebgram", "Influencer"), ["Guru Les"] = T("Guru Les", "Tutor"),
	["Pegawai Kantor"] = T("Pegawai Kantor", "Office worker"), ["Anak Sultan"] = T("Anak Sultan", "Rich kid"),
	["Penjual Online"] = T("Penjual Online", "Online seller"), ["Perawat"] = T("Perawat", "Nurse"),
	["Dokter Muda"] = T("Dokter Muda", "Junior doctor"), ["Kurir Malam"] = T("Kurir Malam", "Night courier"),
}
local function word(value)
	return GAME_WORDS[value] or T(tostring(value), tostring(value))
end

local MONTH_EN = { Januari = "January", Februari = "February", Maret = "March", April = "April", Mei = "May",
	Juni = "June", Juli = "July", Agustus = "August", September = "September", Oktober = "October",
	November = "November", Desember = "December" }
local function dateText(value)
	if data.opts.lang ~= "en" then return tostring(value) end
	local out = tostring(value):gsub("%a+", MONTH_EN)
	return out
end

local holdUntil = 0

local function status(text)
	if os.clock() >= holdUntil and statusText.id ~= text.id then statusText, dirty = text, true end
end

function dewa.pushLog(text)
	local msg = tr(text)
	if msg == "" then return end
	local stamp = os.date("%H:%M:%S")
	if dewa.lastLog == msg and dewa.log[1] then
		dewa.lastLogCount = dewa.lastLogCount + 1
		dewa.log[1] = "[" .. stamp .. "] " .. msg .. " (x" .. dewa.lastLogCount .. ")"
		return
	end
	dewa.lastLog, dewa.lastLogCount = msg, 1
	table.insert(dewa.log, 1, "[" .. stamp .. "] " .. msg)
	if #dewa.log > dewa.logLimit then table.remove(dewa.log) end
end

local function note(text)
	statusText, holdUntil, dirty = text, os.clock() + 4, true
	dewa.pushLog(text)
end

function dewa.uptimeText()
	local elapsed = math.max(0, math.floor(os.clock() - session.startedAt))
	local h = math.floor(elapsed / 3600)
	local m = math.floor((elapsed % 3600) / 60)
	local s = elapsed % 60
	if h > 0 then return string.format(L("%dj %dm %dd", "%dh %dm %ds"), h, m, s) end
	if m > 0 then return string.format(L("%dm %dd", "%dm %ds"), m, s) end
	return string.format(L("%dd", "%ds"), s)
end

function dewa.rpm()
	local mins = math.max((os.clock() - session.startedAt) / 60, 0.05)
	return math.floor(session.income / mins)
end

local autoload = true
local defaults = { flags = table.clone(data.flags), opts = table.clone(data.opts) }

local function readJson(file)
	if not (readfile and isfile) then return nil end
	local ok, saved = pcall(function()
		if not isfile(file) then return nil end
		return HttpService:JSONDecode(readfile(file))
	end)
	if ok and type(saved) == "table" then return saved end
	return nil, not ok
end

local function writeJson(file, value)
	if not writefile then return false end
	return (pcall(function() writefile(file, HttpService:JSONEncode(value)) end))
end

local dataBlocked = false

local function writeConfig()
	return writeJson(CONFIG_FILE, {
		schemaVersion = dewa.schemaVersion, autoload = autoload,
		flags = data.flags, opts = data.opts, upgradeItems = data.upgradeItems,
	})
end

-- learned data + auto-persist config when autoload is enabled
local function save()
	if not dataBlocked then
		writeJson(DATA_FILE, { prices = data.prices, codes = data.codes, stories = data.stories, spotsRel = data.spotsRel })
	end
	if autoload then writeConfig() end
end

local function applyConfig(config)
	for k in pairs(data.flags) do
		if type(config.flags) == "table" and type(config.flags[k]) == "boolean" then data.flags[k] = config.flags[k] end
	end
	for k, v in pairs(data.opts) do
		if type(config.opts) == "table" and type(config.opts[k]) == type(v) then data.opts[k] = config.opts[k] end
	end
	table.clear(data.upgradeItems)
	if type(config.upgradeItems) == "table" then
		for k, v in pairs(config.upgradeItems) do data.upgradeItems[k] = v end
	end
	if data.opts.lang ~= "en" then data.opts.lang = "id" end
end

local function resetConfig()
	for k, v in pairs(defaults.flags) do data.flags[k] = v end
	for k, v in pairs(defaults.opts) do data.opts[k] = v end
	table.clear(data.upgradeItems)
	for _, item in ipairs(ITEMS) do data.upgradeItems[item] = true end
	if autoload then writeConfig() end
end

local function load()
	local learned, broken = readJson(DATA_FILE)
	if broken and writefile then
		dataBlocked = not pcall(function() writefile(DATA_FILE .. ".rusak", readfile(DATA_FILE)) end)
	end
	local sources = {}
	if learned then
		sources = { learned }
	else
		for _, file in ipairs(OLD_DATA_FILES) do
			local old = readJson(file)
			if old then table.insert(sources, old) end
		end
	end
	-- old files hold world positions, which go stale when the plot changes: not imported
	for _, saved in ipairs(sources) do
		for _, key in ipairs({ "spotsRel", "prices", "codes", "stories" }) do
			if type(saved[key]) == "table" then
				for k, v in pairs(saved[key]) do data[key][k] = v end
			end
		end
	end
	local config = readJson(CONFIG_FILE)
	if config and config.autoload == true then
		autoload = true
		applyConfig(config)
		if (tonumber(config.schemaVersion) or 0) < dewa.schemaVersion then
			data.opts.autoRejoin = true
			data.opts.autoRetry = true
			data.opts.autoSpot = true
			data.opts.roiSort = true
			data.opts.hudBadge = true
			data.opts.strictPelamar = true
			data.opts.maxUpgradesPerCycle = math.max(1, tonumber(data.opts.maxUpgradesPerCycle) or 6)
			writeConfig()
		end
	end
end
load()
if data.opts.lang ~= "en" then data.opts.lang = "id" end

local function sortedIds()
	local ids = {}
	for id in pairs(state.rooms) do table.insert(ids, id) end
	table.sort(ids)
	return ids
end

local function tenantOf(id)
	local room = state.rooms[id]
	return room and room.Tenant
end

local catchThief

local function merge(push)
	if type(push) ~= "table" or type(push.Errands) ~= "table" then return end
	if type(push.Version) == "number" then
		if push.Version < state.version then return end
		state.version = push.Version
	end
	state.ready = true
	state.errands, state.trash, state.works = push.Errands, push.Trash or {}, push.Works or {}
	state.level, state.reputation = push.Level, push.Reputation
	state.waiting, state.thief, state.groups = push.Waiting, push.Thief, push.Groups or {}
	-- pushes may be partial: update what arrived, keep the rest
	if type(push.Lots) == "table" then
		for _, lot in pairs(push.Lots) do
			if type(lot) == "table" and lot.Id ~= nil then
				local known = state.lots[lot.Id] or {}
				for k, v in pairs(lot) do known[k] = v end
				state.lots[lot.Id] = known
			end
		end
	end
	if type(push.Facilities) == "table" then
		for k, v in pairs(push.Facilities) do state.facilities[k] = v end
	end
	if type(push.Cash) == "number" then
		if session.cash and push.Cash > session.cash then session.income = session.income + push.Cash - session.cash end
		session.cash, state.cash = push.Cash, push.Cash
	end
	for _, room in pairs(push.Rooms or {}) do
		if type(room) == "table" and room.Id then
			local known = state.rooms[room.Id]
			if known and known.Items then
				local items = {}
				for k, v in pairs(known.Items) do items[k] = v end
				for k, v in pairs(room.Items or {}) do items[k] = v end
				room.Items = items
			end
			state.rooms[room.Id] = room
			if room.Tenant and room.Tenant.New then moveQueue[room.Id] = true end
		end
	end
	if not state.waiting then pending = nil end
	local live = {}
	for _, group in pairs(state.groups) do
		if type(group) == "table" and group.Id ~= nil then live[group.Id] = true end
	end
	for id in pairs(joined) do
		if not live[id] then joined[id] = nil end
	end
	dirty, wake = true, true
	if state.thief and catchThief then catchThief() end
end

local MONTHS = { Januari = 1, Februari = 2, Maret = 3, April = 4, Mei = 5, Juni = 6, Juli = 7,
	Agustus = 8, September = 9, Oktober = 10, November = 11, Desember = 12 }

local function dayNumber(text)
	local d, m, y = tostring(text):match("^(%d+) (%a+) (%d+)$")
	return d and MONTHS[m] and (tonumber(y) * 10000 + MONTHS[m] * 100 + tonumber(d))
end

local function judge(applicant, answers)
	local marks, reasons, unsure = {}, {}, {}
	local function mark(key, why)
		if not marks[key] then marks[key] = true table.insert(reasons, why) end
	end
	local card = type(applicant) == "table" and applicant.Card
	if type(card) ~= "table" or type(card.Photo) ~= "table" or type(applicant.Look) ~= "table" then
		return marks, reasons, { T("data kartu tidak lengkap", "incomplete card data") }
	end
	local function checkAsset(value, good, bad, key, why)
		value = tostring(value)
		if value == good then return end
		if value:sub(-#bad) == bad then mark(key, why) else table.insert(unsure, T(why.id .. " tidak dikenal: " .. value, why.en .. " unknown: " .. value)) end
	end
	checkAsset(card.Title, "ktp_dasar", "_typo", "Judul", T("Judul kartu salah", "Wrong card title"))
	checkAsset(card.Emblem, "lambang_asli", "_palsu", "Lambang", T("Lambang palsu", "Fake emblem"))
	checkAsset(card.UV, "ktp_uv_asli", "_palsu", "UV", T("Sinar UV palsu", "Fake UV mark"))

	local expiry, today = dayNumber(card.Expiry), dayNumber(applicant.Today)
	if not expiry or not today then
		table.insert(unsure, T("tanggal tidak terbaca", "unreadable date"))
	elseif expiry < today then
		mark("Berlaku", T("Kartu kedaluwarsa", "Card expired"))
	end
	for _, key in ipairs({ "User", "Face", "Skin", "Hair", "HairColor", "Glasses" }) do
		if card.Photo[key] ~= applicant.Look[key] then mark("Foto", T("Foto tidak cocok", "Photo does not match")) end
	end

	local prefix = tostring(card.Number):match("^(%u+)%-")
	local expected = CITY_CODES[card.City] or data.codes[card.City]
	if not prefix then
		table.insert(unsure, T("nomor kartu aneh", "odd card number"))
	elseif expected then
		if prefix ~= expected then mark("Kode", T("Kode nomor tidak cocok asal", "Number code does not match city")) end
	else
		local taken = FOREIGN_CODES[prefix]
		for _, code in pairs(CITY_CODES) do taken = taken or code == prefix end
		for _, code in pairs(data.codes) do taken = taken or code == prefix end
		if taken then
			mark("Kode", T("Kode nomor milik kota lain", "Number code belongs to another city"))
		else
			table.insert(unsure, T("kode kota " .. tostring(card.City) .. " belum diketahui", "city code for " .. tostring(card.City) .. " not known yet"))
		end
	end

	local move = answers and answers.Move
	if move and data.stories[move:lower()] then mark("Cerita", T("Cerita tidak masuk akal", "Story does not make sense")) end
	return marks, reasons, unsure
end

local nextSlot = 0
local function invoke(action, payload, urgent)
	if not urgent then
		while catching and running do task.wait() end
		local now = os.clock()
		local at = math.max(now, nextSlot)
		nextSlot = at + math.max(data.opts.gap, dewa.rateBackoff)
		if at > now then task.wait(at - now) end
	end
	if not running then return nil, T("dihentikan", "stopped") end
	local done, ok, result, push = false, false, nil, nil
	task.spawn(function()
		ok, result, push = pcall(function() return Request:InvokeServer(action, payload) end)
		if ok and running then merge(push) end
		done = true
	end)
	local deadline = os.clock() + CALL_TIMEOUT
	while not done do
		if os.clock() > deadline then
			dewa.rateHits = dewa.rateHits + 1
			dewa.rateBackoff = math.min(1.0, math.max(0.15, dewa.rateBackoff + 0.15))
			return nil, T("server tidak membalas", "server did not reply")
		end
		task.wait()
	end
	if not ok then
		dewa.rateHits = dewa.rateHits + 1
		dewa.rateBackoff = math.min(1.0, math.max(0.1, dewa.rateBackoff + 0.1))
		return nil, result
	end
	if dewa.rateBackoff > 0 then
		dewa.rateHits = 0
		dewa.rateBackoff = math.max(0, dewa.rateBackoff - 0.05)
	end
	return result
end

local function describe(value, lang)
	if type(value) ~= "table" then return tostring(value) end
	if value.id and value.en then return value[lang or data.opts.lang] end
	local parts = {}
	for k, v in pairs(value) do
		if type(v) ~= "table" then table.insert(parts, tostring(k) .. "=" .. tostring(v)) end
	end
	return table.concat(parts, ", ")
end

local MOVE_NAMES = { T("Diam", "Stay"), T("Teleport", "Teleport"), T("Tween", "Glide") }
local TWEEN_SPEED = 240
local warned = {}

local function rootPart()
	local character = LocalPlayer.Character
	return character and character:FindFirstChild("HumanoidRootPart")
end

local function sane(p)
	return p and p.X == p.X and p.Y == p.Y and p.Z == p.Z
		and math.abs(p.X) < 1e5 and math.abs(p.Y) < 1e5 and math.abs(p.Z) < 1e5
end

-- Spots are stored relative to one reference part of the player's own plot, so they follow
-- the plot to another slot after a rejoin. The plot is detected at runtime by an owner mark.
local sessionSpots = {}
local plot = { model = nil, base = nil, scannedAt = -10 }
-- measured on PlaceId 80903798759215: each plot is a Model directly under Workspace.Estate
local ESTATE_NAME = "Estate"

local function isMine(value)
	if value == LocalPlayer or value == LocalPlayer.UserId then return true end
	return value == LocalPlayer.Name or value == tostring(LocalPlayer.UserId)
end

local function ownerMarked(inst)
	for _, value in pairs(inst:GetAttributes()) do
		if isMine(value) then return true end
	end
	if inst:IsA("ValueBase") then return false end
	for _, child in ipairs(inst:GetChildren()) do
		if child:IsA("ValueBase") and isMine(child.Value) then return true end
	end
	return inst.Name:find(LocalPlayer.Name, 1, true) ~= nil or inst.Name:find(tostring(LocalPlayer.UserId), 1, true) ~= nil
end

local function partsOf(model)
	local parts = {}
	for _, part in ipairs(model:GetDescendants()) do
		if part:IsA("BasePart") then table.insert(parts, part) end
	end
	return parts
end

local function signature(part)
	return string.format("%s|%.1f|%.1f|%.1f", part.Name, part.Size.X, part.Size.Y, part.Size.Z)
end

local function pickBase(parts)
	local count = {}
	for _, part in ipairs(parts) do
		local key = signature(part)
		count[key] = (count[key] or 0) + 1
	end
	local best, bestArea
	for _, part in ipairs(parts) do
		local area = part.Size.X * part.Size.Z
		if part.Anchored and count[signature(part)] == 1 and (not best or area > bestArea) then best, bestArea = part, area end
	end
	return best
end

local function textMarked(inst)
	if not (inst:IsA("TextLabel") or inst:IsA("TextButton")) then return false end
	local display = LocalPlayer.DisplayName
	return inst.Text:find(LocalPlayer.Name, 1, true) ~= nil or (#display >= 4 and inst.Text:find(display, 1, true) ~= nil)
end

local function usePlot(model)
	plot.model, plot.base = model, pickBase(partsOf(model))
	return plot
end

-- automatic only when exactly one plot carries the player's mark
local function findPlot()
	if plot.model and plot.model.Parent then return plot end
	if os.clock() - plot.scannedAt < 5 then return nil end
	plot.scannedAt, plot.model, plot.base = os.clock(), nil, nil
	local estate = workspace:FindFirstChild(ESTATE_NAME)
	if not estate then return nil end
	local match, matches = nil, 0
	for _, model in ipairs(estate:GetChildren()) do
		if model:IsA("Model") then
			local marked = ownerMarked(model)
			if not marked then
				for _, inst in ipairs(model:GetDescendants()) do
					if ownerMarked(inst) or textMarked(inst) then marked = true break end
				end
			end
			if marked then match, matches = model, matches + 1 end
		end
	end
	if matches ~= 1 then return nil end
	return usePlot(match)
end

-- manual choice: the plot under the character's feet
local function claimHere()
	local root, estate = rootPart(), workspace:FindFirstChild(ESTATE_NAME)
	if not (root and estate) then return nil end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { LocalPlayer.Character }
	local hit = workspace:Raycast(root.Position, Vector3.new(0, -50, 0), params)
	local node = hit and hit.Instance
	while node and node.Parent ~= estate do node = node.Parent end
	return node and usePlot(node)
end

local function valid(values)
	return type(values) == "table" and #values == 12
end

-- the stored reference part must exist exactly once, otherwise there is no safe position
local function anchorFor(saved)
	local found = findPlot()
	if not found then return nil end
	if found.base and found.base.Parent and signature(found.base) == saved then return found.base end
	local match, matches = nil, 0
	for _, part in ipairs(partsOf(found.model)) do
		if signature(part) == saved then match, matches = part, matches + 1 end
	end
	return matches == 1 and match or nil
end

local function hasSpot(id)
	return sessionSpots[tostring(id)] ~= nil or data.spotsRel[tostring(id)] ~= nil
end

local function locate(id)
	local key = tostring(id)
	if valid(sessionSpots[key]) then return CFrame.new(table.unpack(sessionSpots[key])).Position end
	local spot = data.spotsRel[key]
	if type(spot) ~= "table" or not valid(spot.rel) then return nil end
	local base = anchorFor(spot.base)
	return base and base.CFrame:ToWorldSpace(CFrame.new(table.unpack(spot.rel))).Position
end

-- returns ok, followsPlot
local function saveSpot(id)
	local root = rootPart()
	if not root then return false end
	local key = tostring(id)
	plot.scannedAt = -10
	local found = findPlot() or claimHere()
	if found and found.base then
		data.spotsRel[key] = { base = signature(found.base), rel = { found.base.CFrame:ToObjectSpace(root.CFrame):GetComponents() } }
		sessionSpots[key] = nil
		save()
	else
		sessionSpots[key] = { root.CFrame:GetComponents() }
		data.spotsRel[key] = nil
		save()
	end
	warned[id] = nil
	return true, found ~= nil and found.base ~= nil
end

local function moveTo(pos, instant)
	local root = rootPart()
	if data.opts.move == 1 or not root or not sane(pos) then return end
	local goal = pos
	if (goal - root.Position).Magnitude < 8 then return end
	local character = LocalPlayer.Character
	local hum = character and character:FindFirstChildOfClass("Humanoid")
	if hum and hum.Sit then hum.Sit = false end
	local target = CFrame.new(goal)
	if data.opts.move == 2 or instant then
		root.CFrame = target
		task.wait(0.05)
		return
	end
	local seconds = math.clamp((goal - root.Position).Magnitude / TWEEN_SPEED, 0.05, 6)
	local tween = TweenService:Create(root, TweenInfo.new(seconds, Enum.EasingStyle.Linear), { CFrame = target })
	tween:Play()
	local finish = os.clock() + seconds
	while os.clock() < finish do
		if catching or not running then tween:Cancel() return end
		task.wait()
	end
end

local function goTo(id)
	while catching and running do task.wait() end
	local pos = locate(id)
	if pos then
		moveTo(pos)
	elseif data.opts.move ~= 1 and not warned[id] then
		warned[id] = true
		note(T("Posisi kamar " .. id .. " belum disimpan", "Room " .. id .. " position is not saved"), false)
	end
end

local function ready(key)
	local f = fails[key]
	if not f then return true end
	if os.clock() >= f.at then return true end
	if f.buy and f.n >= 3 and f.cash ~= nil and state.cash ~= nil then
		return state.cash >= f.cash * 1.15 or (state.cash - f.cash) >= 100000
	end
	return false
end

local function fail(key, label, reply, buy)
	local table_ = buy and BUY_BACKOFF or BACKOFF
	local entry = fails[key] or { n = 0 }
	entry.n = entry.n + 1
	entry.buy, entry.cash = buy, state.cash
	entry.at = os.clock() + table_[math.min(entry.n, #table_)]
	fails[key] = entry
	note(T(label.id .. " ditunda: " .. describe(reply, "id"), label.en .. " delayed: " .. describe(reply, "en")), false)
end

catchThief = function()
	if catching or paused or not running or not data.flags.Maling or not state.thief or not ready("catch") then return end
	catching = true
	task.spawn(function()
		local ok, err = pcall(function()
			status(T("MALING! menangkap", "THIEF! catching"))
			local reply
			for try = 1, 5 do
				reply = invoke("Catch", nil, true)
				if not state.thief or (type(reply) == "table" and reply.Reward) then
					fails.catch = nil
					session.done = session.done + 1
					session.caught = session.caught + 1
					local bonus = type(reply) == "table" and reply.Reward and (" +" .. reply.Reward) or ""
					note(T("Maling tertangkap" .. bonus, "Thief caught" .. bonus))
					return
				end
				if try == 2 then
					local pos = type(state.thief) == "table" and locate(state.thief.Room)
					if pos then moveTo(pos, true) end
				end
				task.wait(0.06)
				if paused or not running then return end
			end
			fail("catch", T("Tangkap maling", "Catch thief"), reply)
		end)
		if not ok then fail("catch", T("Tangkap maling", "Catch thief"), err) end
		catching, wake = false, true
	end)
end

local function sortedLots()
	local lots = {}
	for _, lot in pairs(state.lots) do table.insert(lots, lot) end
	table.sort(lots, function(a, b) return a.Id < b.Id end)
	return lots
end

local function lotLevel(id, field)
	for _, lot in pairs(state.lots) do
		if lot.Id == id then return lot[field] end
	end
end

local function purchases(cat)
	local out = {}
	if cat == "bangun" then
		if not next(state.works) then
			for _, lot in ipairs(sortedLots()) do
				table.insert(out, { key = "open" .. lot.Id, label = T("Bangun kamar", "Build room"), action = "Open",
					payload = { Lot = lot.Id }, priceKey = "open",
					done = function(reply) return type(reply) == "table" and reply.Room ~= nil end })
			end
		end
	elseif cat == "fasilitas" then
		for _, name in ipairs(FACILITIES) do
			if state.facilities[name] ~= true then
				table.insert(out, { key = "fas:" .. name, label = T("Beli fasilitas " .. word(name).id, "Buy facility " .. word(name).en), action = "Facility",
					payload = { Key = name }, priceKey = "fas:" .. name,
					done = function() return state.facilities[name] == true end })
			end
		end
		if data.opts.roiSort then
			table.sort(out, function(a, b)
				local pa = data.prices[a.priceKey] or math.huge
				local pb = data.prices[b.priceKey] or math.huge
				if pa ~= pb then return pa < pb end
				return a.key < b.key
			end)
		end
	else
		for _, lot in ipairs(sortedLots()) do
			for _, field in ipairs(LOT_FIELDS) do
				local id, level = lot.Id, lot[field]
				if type(level) == "number" then
					table.insert(out, { key = "petak:" .. field .. id .. "@" .. level, level = level, action = field,
						label = T("Upgrade " .. word(field).id .. " petak " .. id, "Upgrade " .. word(field).en .. " plot " .. id), payload = { Lot = id },
						priceKey = "petak:" .. field .. "@" .. level,
						done = function() return (lotLevel(id, field) or 0) > level end })
				end
			end
		end
		table.sort(out, function(a, b)
			if data.opts.roiSort then
				local pa = data.prices[a.priceKey] or math.huge
				local pb = data.prices[b.priceKey] or math.huge
				if pa ~= pb then return pa < pb end
			end
			if a.level ~= b.level then return a.level < b.level end
			return a.key < b.key
		end)
	end
	return out
end

local function affordable(priceKey)
	return state.cash ~= nil and state.cash - (data.prices[priceKey] or 0) >= data.opts.reserve
end

local function buy(item)
	local cash = state.cash
	local reply = invoke(item.action, item.payload)
	if not item.done(reply) then return false, reply end
	if cash and state.cash and cash > state.cash then
		data.prices[item.priceKey] = cash - state.cash
		save()
	end
	session.bought = session.bought + 1
	note(T(item.label.id .. " berhasil", item.label.en .. " done"))
	return true
end

local function upgrade(id, item)
	local room = state.rooms[id]
	local level = room and room.Items and room.Items[item]
	if not level then return false end
	local cash = state.cash
	local reply = invoke("Upgrade", { Item = item, Room = id })
	local after = (state.rooms[id] and state.rooms[id].Items and state.rooms[id].Items[item]) or level
	if after <= level then return false, reply end
	if cash and state.cash and cash > state.cash then
		data.prices[item .. "@" .. level] = cash - state.cash
		save()
	end
	session.upgraded = session.upgraded + 1
	note(T("Upgrade " .. word(item).id .. " kamar " .. id .. " ke level " .. after,
		"Upgraded " .. word(item).en .. " in room " .. id .. " to level " .. after))
	return true
end

local function startRepair(id)
	goTo(id)
	local started = os.clock()
	local begin = invoke("RepairStart", { Room = id })
	if type(begin) ~= "table" or not begin.Key then return false, begin end
	repairing = { id = id, started = started, nextTry = started + data.opts.repairWait, tries = 0 }
	return true
end

local function finishRepair()
	local job = repairing
	goTo(job.id)
	local reply = invoke("Repair", nil)
	job.tries = job.tries + 1
	local tenant = tenantOf(job.id)
	if (type(reply) == "table" and reply.Room) or not (tenant and tenant.Broken) then
		local took = os.clock() - job.started
		data.opts.repairWait = job.tries > 1 and math.min(12, took) or math.max(REPAIR_FIRST, data.opts.repairWait - 0.25)
		save()
		repairing = nil
		session.repaired = session.repaired + 1
		note(T("Perbaikan kamar " .. job.id .. " selesai", "Room " .. job.id .. " repaired"))
		return true
	end
	if os.clock() - job.started > REPAIR_LIMIT then
		repairing = nil
		return false, reply
	end
	job.nextTry = os.clock() + 0.35
	return true
end

local function collect(id)
	goTo(id)
	local bill = invoke("Collect", { Room = id })
	if type(bill) ~= "table" or not bill.Payment then return false, bill end
	local paid
	local finish = os.clock() + 4
	repeat
		paid = invoke("Pay", { Neat = true })
		if type(paid) == "table" and paid.Received then
			session.collected = session.collected + 1
			note(T("Sewa kamar " .. id .. " +" .. tostring(paid.Received), "Room " .. id .. " rent +" .. tostring(paid.Received)))
			return true
		end
		task.wait(0.1)
	until os.clock() > finish or not running
	return false, paid
end

local function decide(accept)
	local current = pending
	if not current or current.sent then return end
	current.sent = true
	local marks = judge(current.applicant, current.answers)
	local result = invoke("Decide", { Accept = accept, Marks = marks })
	if type(result) ~= "table" or result.Correct == nil then
		current.sent = false
		return false, result
	end
	local card = current.applicant.Card
	local storyFlag = false
	for _, row in pairs(result.Rows or {}) do
		if tostring(row.Text):find("Cerita", 1, true) then storyFlag = true end
	end
	if storyFlag and current.answers.Move then data.stories[current.answers.Move:lower()] = true end
	local prefix = tostring(card.Number):match("^(%u+)%-")
	if result.Correct and accept and prefix and not marks.Kode and card.City then data.codes[card.City] = prefix end
	save()
	local name = tostring(card.Name)
	if accept then session.accepted = session.accepted + 1 else session.rejected = session.rejected + 1 end
	if result.Correct == false then session.wrong = session.wrong + 1 end
	note(T((accept and "Terima " or "Tolak ") .. name .. (result.Correct and " (benar)" or " (SALAH)"),
		(accept and "Accepted " or "Rejected ") .. name .. (result.Correct and " (correct)" or " (WRONG)")), result.Correct)
	if accept and result.Room then moveQueue[result.Room] = true end
	if result.Correct == false and data.flags.Pelamar and data.opts.pelamarSafe then
		data.flags.Pelamar = false
		status(T("Keputusan salah: Pelamar otomatis dimatikan, cek tebakan manual", "Wrong decision: auto applicants turned off, check it manually"))
	end
	pending = nil
	return true
end

local function callApplicant()
	local reply = invoke("Next", nil)
	if type(reply) ~= "table" or type(reply.Applicant) ~= "table" or type(reply.Applicant.Card) ~= "table" then
		return false, reply
	end
	local current = { applicant = reply.Applicant, answers = {} }
	pending = current
	for _, key in ipairs({ "Work", "Move" }) do
		if pending ~= current then return true end
		local answer = invoke("Ask", { Key = key })
		if type(answer) == "table" then current.answers[key] = answer.Answer end
	end
	dirty = true
	return true
end

local function judgePending()
	local marks, reasons, unsure = judge(pending.applicant, pending.answers)
	if next(marks) then return false, reasons, unsure end
	if #unsure > 0 then
		if not data.opts.strictPelamar then return false, reasons, unsure end
		return nil, reasons, unsure
	end
	return true, reasons, unsure
end

function dewa.autoScanSpots(force)
	if not force and not data.opts.autoSpot then return 0 end
	local found = findPlot()
	if not (found and found.model and found.base) then return 0 end
	local ids = sortedIds()
	if #ids == 0 then return 0 end
	local savedCount = 0
	for _, id in ipairs(ids) do
		if force or not hasSpot(id) then
			local key = tostring(id)
			local targetNameA = "kamar " .. key
			local targetNameB = "room " .. key
			local targetNameC = "kamar" .. key
			local targetNameD = "room" .. key
			local candidate, matches = nil, 0
			local numId = tonumber(id)
			local padded = numId and string.format("%02d", numId) or ""
			for _, inst in ipairs(found.model:GetDescendants()) do
				local nm = inst.Name:lower():gsub("[_%-%s]+", " ")
				local matched = nm == targetNameA or nm == targetNameB or nm == targetNameC or nm == targetNameD
					or nm == ("slot " .. key) or nm == ("slot" .. key)
				if not matched then
					local attr = inst:GetAttribute("Room") or inst:GetAttribute("RoomId")
					if attr ~= nil and tostring(attr) == key then matched = true end
				end
				if not matched and inst:IsA("ValueBase") and (inst.Name == "Room" or inst.Name == "RoomId") then
					if tostring(inst.Value) == key then matched = true end
				end
				if not matched and (inst:IsA("TextLabel") or inst:IsA("TextButton")) then
					local tx = inst.Text:lower():gsub("[_%-%s]+", " "):gsub("^%s+", ""):gsub("%s+$", "")
					matched = tx == targetNameA or tx == targetNameB or tx == key or (padded ~= "" and tx == padded)
				end
				if matched then
					local guiObj = inst:FindFirstAncestorWhichIsA("LayerCollector")
					local adornee = guiObj and (guiObj:IsA("BillboardGui") or guiObj:IsA("SurfaceGui")) and guiObj.Adornee
					local part = (adornee and adornee:IsA("BasePart") and adornee)
						or (adornee and adornee:IsA("Model") and (adornee.PrimaryPart or adornee:FindFirstChildWhichIsA("BasePart")))
						or (inst:IsA("BasePart") and inst)
						or inst:FindFirstAncestorWhichIsA("BasePart")
						or (inst:IsA("Model") and (inst.PrimaryPart or inst:FindFirstChildWhichIsA("BasePart")))
					if part and part ~= found.base then
						if not candidate or (candidate.Position - part.Position).Magnitude > 6 then
							candidate, matches = part, matches + 1
						end
					end
				end
			end
			if matches == 1 and candidate then
				local targetCf = CFrame.new(candidate.Position + Vector3.new(0, 3, 0))
				data.spotsRel[key] = { base = signature(found.base), rel = { found.base.CFrame:ToObjectSpace(targetCf):GetComponents() } }
				sessionSpots[key] = nil
				warned[id] = nil
				savedCount = savedCount + 1
			end
		end
	end
	if savedCount > 0 then
		session.autoSpots = session.autoSpots + savedCount
		save()
		note(T("Auto-spot menemukan " .. savedCount .. " kamar", "Auto-spot saved " .. savedCount .. " room(s)"))
	end
	return savedCount
end

local function plan()
	local list = {}
	if not state.ready then return list end
	local flags = data.flags
	local function add(key, label, run, isBuy)
		table.insert(list, { key = key, label = label, run = run, buy = isBuy })
	end
	local function call(action, payload, done)
		return function()
			local result = invoke(action, payload)
			if done(result) then return true end
			return false, result
		end
	end
	local ids = sortedIds()
	local free = repairing == nil
	if repairing then
		local tenant = tenantOf(repairing.id)
		if not (tenant and tenant.Broken) then
			repairing, free = nil, true
		elseif os.clock() >= repairing.nextTry then
			add("repair" .. repairing.id, T("Selesaikan perbaikan kamar " .. repairing.id, "Finish repair, room " .. repairing.id), finishRepair)
		end
	end
	local tour = state.errands.Tour
	if free and flags.Tur and tour and tour.Stage == "Ask" then
		add("tour" .. tostring(tour.Room), T("Layani tur", "Serve tour"), function()
			if tour.Room then goTo(tour.Room) end
			local r = invoke("Errand", { Do = "Tour" })
			local now = state.errands.Tour
			if not (now and now.Stage == "Ask") then note(T("Tur dilayani", "Tour served")) return true end
			return false, r
		end)
	end
	if free and flags.Perbaikan then
		for _, id in ipairs(ids) do
			local tenant = tenantOf(id)
			if tenant and tenant.Broken then
				add("repair" .. id, T("Perbaiki kamar " .. id .. " (" .. word(tenant.Broken).id .. ")",
					"Repair room " .. id .. " (" .. word(tenant.Broken).en .. ")"),
					function() return startRepair(id) end)
			end
		end
	end
	if free then
		for _, id in ipairs(ids) do
			local tenant = tenantOf(id)
			if tenant and tenant.Due and (flags.Sewa or (flags.PindahMasuk and tenant.New)) then
				add("collect" .. id, T("Tagih kamar " .. id, "Collect room " .. id), function() return collect(id) end)
			end
		end
	end
	if flags.Pelamar and state.waiting then
		if not pending then
			add("next", T("Panggil pelamar", "Call applicant"), callApplicant)
		elseif not pending.sent then
			local accept = judgePending()
			if accept ~= nil then
				add("decide", accept and T("Terima pelamar", "Accept applicant") or T("Tolak pelamar", "Reject applicant"), function() return decide(accept) end)
			end
		end
	end
	if free and flags.PindahMasuk then
		for _, id in ipairs(ids) do
			local tenant = tenantOf(id)
			if fails["move" .. id] and fails["move" .. id].n >= 4 then moveQueue[id] = nil end
			if moveQueue[id] and tenant and not tenant.Due then
				add("move" .. id, T("Pindah masuk kamar " .. id, "Move in, room " .. id), function()
					goTo(id)
					local r = invoke("MoveIn", { Room = id })
					if type(r) ~= "table" then return false, r end
					moveQueue[id] = nil
					note(T("Pindah masuk kamar " .. id .. " selesai", "Moved tenant into room " .. id))
					return true
				end)
			end
		end
	end
	if flags.Nongkrong then
		for _, group in pairs(state.groups) do
			if type(group) == "table" and group.Id ~= nil and not joined[group.Id] then
				add("join" .. tostring(group.Id), T("Gabung nongkrong", "Join hangout"), call("Join", { Group = group.Id }, function(r)
					if r == true then
						joined[group.Id] = true
						note(T("Gabung nongkrong #" .. tostring(group.Id), "Joined hangout #" .. tostring(group.Id)))
						return true
					end
					return false
				end))
			end
		end
	end
	if free then
		local errands = state.errands
		local carry, bins, packages = errands.Carry, errands.Bins or {}, errands.Packages or {}
		if flags.Paket then
			if carry and carry.Kind == "Package" then
				add("deliver", T("Antar paket", "Deliver package"), call("Errand", { Do = "Deliver" }, function()
					if not state.errands.Carry then
						note(T("Paket diantar", "Package delivered"))
						return true
					end
					return false
				end))
			elseif not carry and type(packages[1]) == "table" and packages[1].Id ~= nil then
				local id = packages[1].Id
				add("take" .. tostring(id), T("Ambil paket", "Take package"), call("Errand", { Do = "Take", Id = id }, function()
					if state.errands.Carry ~= nil then
						note(T("Paket diambil #" .. tostring(id), "Package taken #" .. tostring(id)))
						return true
					end
					return false
				end))
			end
		end
		if flags.Sampah then
			if carry and carry.Kind == "Trash" and (#bins == 0 or (carry.Count or 1) >= 2) then
				add("dump", T("Buang sampah", "Dump trash"), call("Errand", { Do = "Dump", Id = 1 }, function()
					if not state.errands.Carry then
						note(T("Sampah dibuang", "Trash dumped"))
						return true
					end
					return false
				end))
			elseif bins[1] ~= nil and (not carry or carry.Kind == "Trash") then
				local id, before = bins[1], carry and carry.Count or 0
				add("bin" .. tostring(id), T("Angkat tong " .. tostring(id), "Lift bin " .. tostring(id)), call("Errand", { Do = "Bin", Id = id }, function()
					local now = state.errands.Carry
					if (now and (now.Count or 1) > before) or not table.find(state.errands.Bins or {}, id) then
						note(T("Tong diangkat #" .. tostring(id), "Bin lifted #" .. tostring(id)))
						return true
					end
					return false
				end))
			end
		end
		if flags.Bersih and state.trash[1] ~= nil then
			local slot = state.trash[1]
			add("clean" .. tostring(slot), T("Bersihkan slot " .. tostring(slot), "Clean spot " .. tostring(slot)), call("Clean", { Slot = slot }, function()
				if not table.find(state.trash, slot) then
					note(T("Slot dibersihkan #" .. tostring(slot), "Spot cleaned #" .. tostring(slot)))
					return true
				end
				return false
			end))
		end
	end
	for _, category in ipairs(CATEGORIES) do
		local cat, flag = category[1], category[3]
		if flags[flag] then
			for _, item in ipairs(purchases(cat)) do
				if ready(item.key) and affordable(item.priceKey) then
					add(item.key, item.label, function() return buy(item) end, true)
				end
			end
		end
	end
	if data.opts.autoUpgrade and state.cash then
		local candidates = {}
		for _, id in ipairs(ids) do
			local items = state.rooms[id].Items
			if items and (data.opts.room == 0 or data.opts.room == id) then
				for _, item in ipairs(ITEMS) do
					local level = items[item]
					local priceKey = item .. "@" .. tostring(level)
					if data.upgradeItems[item] and level and level < data.opts.target and affordable(priceKey)
						and ready("upg" .. id .. item .. level) then
						table.insert(candidates, {
							id = id, item = item, level = level,
							price = data.prices[priceKey] or math.huge,
						})
					end
				end
			end
		end
		table.sort(candidates, function(a, b)
			if data.opts.roiSort and a.price ~= b.price then return a.price < b.price end
			if a.level ~= b.level then return a.level < b.level end
			if a.id ~= b.id then return a.id < b.id end
			return a.item < b.item
		end)
		local limit = math.max(1, math.min(20, tonumber(data.opts.maxUpgradesPerCycle) or 6))
		for i = 1, math.min(limit, #candidates) do
			local c = candidates[i]
			add("upg" .. c.id .. c.item .. c.level,
				T("Upgrade " .. word(c.item).id .. " kamar " .. c.id, "Upgrade " .. word(c.item).en .. " room " .. c.id),
				function() return upgrade(c.id, c.item) end, true)
		end
	end
	return list
end

local function attempt(step)
	local ok, success, reply = pcall(step.run)
	if ok and success then
		fails[step.key] = nil
		session.done = session.done + 1
		local r = repeats[step.key]
		if not r or os.clock() - r.since > 2 then r = { since = os.clock(), n = 0 } repeats[step.key] = r end
		r.n = r.n + 1
		if r.n > 8 and not step.key:find("^repair") then fail(step.key, step.label, T("berulang", "repeating")) end
		return
	end
	fail(step.key, step.label, (not ok and success) or reply or T("ditolak", "rejected"), step.buy)
end

local function tick()
	if not running or catching then return false end
	local job = table.remove(jobs, 1)
	if job then
		local ok, err = pcall(job)
		if not ok then status(T("Error: " .. tostring(err), "Error: " .. tostring(err))) end
		return true
	end
	if paused then return false end
	if state.thief then
		catchThief()
		if catching then return false end
	end
	for _, step in ipairs(plan()) do
		if ready(step.key) then
			status(step.label)
			attempt(step)
			return true
		end
	end
	if state.ready then status(T("Menunggu pekerjaan", "Waiting for work")) end
	return false
end

local rgb = Color3.fromRGB
local BG, PANEL, CARD = rgb(13, 14, 22), rgb(21, 23, 35), rgb(31, 34, 50)
local ACCENT, ACCENT2 = rgb(255, 196, 46), rgb(168, 85, 247)
local TEXT, SUB = rgb(240, 241, 250), rgb(148, 154, 180)
local GOOD, WARN, BAD = rgb(70, 205, 135), rgb(240, 180, 65), rgb(238, 88, 104)
local W, H = 520, 350

local function make(class, parent, props)
	local object = Instance.new(class)
	for k, v in pairs(props) do object[k] = v end
	object.Parent = parent
	return object
end

local function round(object, radius)
	make("UICorner", object, { CornerRadius = UDim.new(0, radius or 8) })
	return object
end

local function money(n)
	if type(n) ~= "number" then return "?" end
	local s = tostring(math.floor(math.abs(n))):reverse():gsub("(%d%d%d)", "%1" .. L(".", ",")):reverse():gsub("^[%.,]", "")
	return (n < 0 and "-Rp" or "Rp") .. s
end

local host = (gethui and gethui()) or LocalPlayer:WaitForChild("PlayerGui")
local gui = make("ScreenGui", host, { Name = "KostAuto", ResetOnSpawn = false, DisplayOrder = 50 })

local window = round(make("Frame", gui, {
	AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(W, H),
	BackgroundColor3 = BG, BorderSizePixel = 0, Active = true,
}), 12)
make("UIStroke", window, { Color = ACCENT, Transparency = 0.45, Thickness = 1.5 })
local zoom = make("UIScale", window, { Scale = 1 })

local header = round(make("Frame", window, { Size = UDim2.fromOffset(W, 40), BackgroundColor3 = PANEL,
	BorderSizePixel = 0, Active = true }), 12)

local function text(parent, content, size, color, props)
	local l = make("TextLabel", parent, {
		BackgroundTransparency = 1, Text = content, TextSize = size or 13, TextColor3 = color or TEXT,
		Font = Enum.Font.GothamMedium, TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd, Size = UDim2.fromScale(1, 1),
	})
	for k, v in pairs(props or {}) do l[k] = v end
	return l
end

local function press(parent, content, x, y, w, h, color, onClick)
	local b = round(make("TextButton", parent, {
		Position = UDim2.fromOffset(x, y), Size = UDim2.fromOffset(w, h), Text = content, TextSize = 12,
		Font = Enum.Font.GothamBold, TextColor3 = TEXT, BackgroundColor3 = color or CARD, BorderSizePixel = 0,
	}), 7)
	b.Activated:Connect(function()
		onClick()
		dirty, wake = true, true
	end)
	return b
end

text(header, "KOST DEWA", 15, ACCENT, { Position = UDim2.fromOffset(12, 0), Size = UDim2.fromOffset(100, 40),
	Font = Enum.Font.GothamBlack })

local KERNING = { 93, 93, 108, 123, 123, 126 }

function dewa.activePreset()
	for name, preset in pairs(dewa.presets) do
		local ok = true
		for k, v in pairs(preset.flags) do
			if data.flags[k] ~= v then ok = false break end
		end
		if ok then
			for k, v in pairs(preset.opts) do
				if k ~= "repairWait" and data.opts[k] ~= v then ok = false break end
			end
		end
		if ok and preset.allItems then
			for _, item in ipairs(ITEMS) do
				if not data.upgradeItems[item] then ok = false break end
			end
		end
		if ok then return name end
	end
	return nil
end

function dewa.applyPreset(name)
	local preset = dewa.presets[name]
	if not preset then return end
	for k, v in pairs(preset.flags) do data.flags[k] = v end
	for k, v in pairs(preset.opts) do data.opts[k] = v end
	if preset.allItems then
		for _, item in ipairs(ITEMS) do data.upgradeItems[item] = true end
	end
	if name == "god" then
		table.clear(fails)
		data.opts.repairWait = math.min(data.opts.repairWait, 3)
	end
	save()
	writeConfig()
	local label = name == "safe" and T("Preset AMAN aktif", "SAFE preset active")
		or name == "rich" and T("Preset CEPAT KAYA aktif", "FAST RICH preset active")
		or T("Preset FULL DEWA aktif", "FULL GOD preset active")
	note(label)
	dirty, wake = true, true
end

function dewa.runFullCycle()
	table.clear(fails)
	session.cycles = session.cycles + 1
	local doneNow, tried = 0, {}
	if state.thief then catchThief() end
	dewa.autoScanSpots(false)
	for _ = 1, 12 do
		if not running or catching then break end
		local picked
		for _, step in ipairs(plan()) do
			if ready(step.key) and not tried[step.key] then picked = step break end
		end
		if not picked then break end
		tried[picked.key] = true
		status(picked.label)
		attempt(picked)
		doneNow = doneNow + 1
	end
	note(T("Siklus #" .. session.cycles .. " selesai (" .. doneNow .. " aksi)", "Cycle #" .. session.cycles .. " done (" .. doneNow .. " actions)"))
	dirty, wake = true, true
end

dewa.badgeGui = make("ScreenGui", host, { Name = "KostDewaBadge", ResetOnSpawn = false, DisplayOrder = 51 })
dewa.badgeFrame = round(make("Frame", dewa.badgeGui, {
	AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, 10, 1, -10), Size = UDim2.fromOffset(390, 26),
	BackgroundColor3 = BG, BackgroundTransparency = 0.08, BorderSizePixel = 0,
}), 8)
make("UIStroke", dewa.badgeFrame, { Color = ACCENT, Transparency = 0.4, Thickness = 1 })
dewa.badgeText = text(dewa.badgeFrame, "KOST DEWA | Menunggu data...", 11, TEXT, {
	Position = UDim2.fromOffset(8, 0), Size = UDim2.fromOffset(374, 26), Font = Enum.Font.GothamBold,
})

function dewa.updateBadge()
	dewa.badgeFrame.Visible = data.opts.hudBadge ~= false
	if not dewa.badgeFrame.Visible then return end
	local stateLbl = paused and "JEDA" or "ON"
	if dewa.rateBackoff > 0 then stateLbl = stateLbl .. " [R]" end
	local lv = tostring(state.level or "-")
	local rep = tostring(state.reputation or "-")
	dewa.badgeText.Text = string.format("DEWA %s | Lv %s | Rep %s | %s (%s/m) | %s",
		stateLbl, lv, rep, money(state.cash), money(dewa.rpm()), tr(statusText))
end

local PAGES = { "Fitur", "Pelamar", "Kamar", "Bangun", "Upgrade", "Karakter", "Log", "Setelan" }
local PAGE_TITLES = { Fitur = T("Utama", "Main"), Karakter = T("Karakter", "Character"), Setelan = T("Setelan", "Settings"),
	Pelamar = T("Pelamar", "Applicants"), Upgrade = T("Upgrade", "Upgrade"), Bangun = T("Bangun", "Build"),
	Kamar = T("Kamar", "Rooms"), Log = T("Log", "Log") }
local page, tabs = "Fitur", {}
local body = make("ScrollingFrame", window, {
	Position = UDim2.fromOffset(108, 46), Size = UDim2.fromOffset(W - 114, H - 72), BackgroundTransparency = 1,
	BorderSizePixel = 0, ScrollBarThickness = 4, ScrollBarImageColor3 = ACCENT, CanvasSize = UDim2.new(),
})
local footer = text(window, "", 11, SUB, { Position = UDim2.fromOffset(12, H - 22), Size = UDim2.fromOffset(W - 24, 18) })
for i, name in ipairs(PAGES) do
	tabs[name] = press(window, name, 8, 46 + (i - 1) * 31, 92, 27, CARD, function()
		page = name
		body.CanvasPosition = Vector2.new(0, 0)
	end)
end

local CONTENT = W - 124
local function row(y, h)
	return round(make("Frame", body, { Position = UDim2.fromOffset(0, y), Size = UDim2.fromOffset(CONTENT, h),
		BackgroundColor3 = CARD, BorderSizePixel = 0 }))
end
local function line(parent, content, x, y, w, size, color)
	return text(parent, content, size, color, { Position = UDim2.fromOffset(x, y), Size = UDim2.fromOffset(w, 18) })
end
local function switch(parent, x, y, on, onClick)
	return press(parent, on and "ON" or "OFF", x, y, 52, 26, on and GOOD or PANEL, onClick)
end
local function stepper(y, label, value, onMinus, onPlus)
	local f = row(y, 36)
	line(f, label, 10, 9, 190, 12, SUB)
	line(f, value, 200, 9, 110, 13)
	press(f, "-", CONTENT - 78, 5, 32, 26, PANEL, function() onMinus() save() end)
	press(f, "+", CONTENT - 40, 5, 32, 26, PANEL, function() onPlus() save() end)
	return y + 40
end
local function info(y, content, color)
	local f = row(y, 36)
	line(f, content, 10, 9, CONTENT - 20, 11, color or SUB)
	return y + 40
end

local views = {}

function views.Fitur()
	local f = row(0, 64)
	line(f, L("Uang ", "Cash ") .. money(state.cash) .. L(" | Sesi ", " | Session ") .. money(session.income)
		.. " (" .. money(dewa.rpm()) .. "/m)", 10, 6, CONTENT - 20, 12, TEXT)
	line(f, "Lv " .. tostring(state.level or "-") .. " | Rep " .. tostring(state.reputation or "-")
		.. L(" | Aksi ", " | Actions ") .. session.done .. " | " .. dewa.uptimeText(), 10, 24, CONTENT - 20, 11, SUB)
	line(f, string.format(L("Maling %d | Sewa %d | Rawat %d | Beli %d | Upg %d | Pelamar +%d/-%d (%d salah)",
		"Thief %d | Rent %d | Fix %d | Buy %d | Upg %d | App +%d/-%d (%d err)"),
		session.caught, session.collected, session.repaired, session.bought, session.upgraded,
		session.accepted, session.rejected, session.wrong), 10, 42, CONTENT - 20, 10, ACCENT)
	local y = 68
	local third = math.floor((CONTENT - 12) / 3)
	local curPreset = dewa.activePreset()
	press(body, L("AMAN", "SAFE"), 0, y, third, 28, curPreset == "safe" and ACCENT or PANEL, function() dewa.applyPreset("safe") end)
	press(body, L("CEPAT KAYA", "FAST RICH"), third + 6, y, third, 28, curPreset == "rich" and ACCENT or PANEL, function() dewa.applyPreset("rich") end)
	press(body, L("FULL DEWA", "FULL GOD"), (third + 6) * 2, y, third, 28, curPreset == "god" and ACCENT or PANEL, function() dewa.applyPreset("god") end)
	y = y + 34
	local half = math.floor((CONTENT - 6) / 2)
	local function all(value)
		for _, feature in ipairs(FEATURES) do data.flags[feature[1]] = value end
		data.opts.autoUpgrade = value and next(data.upgradeItems) ~= nil
		save()
	end
	press(body, L("JALANKAN 1 SIKLUS", "RUN 1 CYCLE"), 0, y, half, 30, ACCENT2, function()
		table.insert(jobs, dewa.runFullCycle)
	end)
	press(body, L("MATIKAN SEMUA", "TURN ALL OFF"), half + 6, y, half, 30, PANEL, function() all(false) end)
	y = y + 36
	local ownTab = { Pelamar = true, Bangun = true, Fasilitas = true, Petak = true }
	for _, feature in ipairs(FEATURES) do
		local key = feature[1]
		if ownTab[key] then continue end
		local item = row(y, 42)
		line(item, tr(feature[2]), 10, 4, CONTENT - 80, 13)
		line(item, tr(feature[3]), 10, 21, CONTENT - 80, 11, SUB)
		switch(item, CONTENT - 60, 8, data.flags[key], function()
			data.flags[key] = not data.flags[key]
			save()
		end)
		y = y + 46
	end
	return y
end

function views.Pelamar()
	local f = row(0, 36)
	line(f, L("Terima / tolak otomatis", "Auto accept / reject"), 10, 9, 220, 13)
	switch(f, CONTENT - 60, 5, data.flags.Pelamar, function()
		data.flags.Pelamar = not data.flags.Pelamar
		save()
	end)
	local y = 40
	local learnedCodes, learnedStories = 0, 0
	for _ in pairs(data.codes) do learnedCodes = learnedCodes + 1 end
	for _ in pairs(data.stories) do learnedStories = learnedStories + 1 end
	y = info(y, L("Data belajar: ", "Learned: ") .. learnedCodes .. L(" kode kota, ", " city codes, ") .. learnedStories .. L(" cerita aneh", " bad stories"))
	if not pending then
		local r = row(y, 36)
		line(r, state.waiting and L("Ada pelamar menunggu", "An applicant is waiting") or L("Belum ada pelamar", "No applicant yet"), 10, 9, 220, 12, SUB)
		if state.waiting then
			press(r, L("PERIKSA", "CHECK"), CONTENT - 90, 5, 82, 26, ACCENT, function() table.insert(jobs, callApplicant) end)
		end
		return y + 40
	end
	local card = pending.applicant.Card
	local accept, reasons, unsure = judgePending()
	local lines = {
		{ tostring(card.Name) .. " - " .. tr(word(card.Job)) .. " (" .. tostring(card.City) .. ")" },
		{ tostring(card.Number) .. L("   berlaku ", "   valid until ") .. dateText(card.Expiry), SUB },
		{ L("Kerja: ", "Work: ") .. tostring(pending.answers.Work or "..."), SUB },
		{ L("Pindah: ", "Moving: ") .. tostring(pending.answers.Move or "..."), SUB },
		{ accept == true and L("SARAN: TERIMA (tidak ada yang janggal)", "ADVICE: ACCEPT (nothing odd)")
			or (accept == false and L("SARAN: TOLAK", "ADVICE: REJECT")) or L("SARAN: cek sendiri", "ADVICE: check yourself"), accept == true and GOOD or (accept == false and BAD or WARN) },
	}
	for _, why in ipairs(reasons) do table.insert(lines, { "- " .. tr(why), BAD }) end
	for _, why in ipairs(unsure) do table.insert(lines, { "? " .. tr(why), WARN }) end
	local box = row(y, #lines * 18 + 12)
	for i, entry in ipairs(lines) do line(box, entry[1], 10, 6 + (i - 1) * 18, CONTENT - 20, 12, entry[2]) end
	y = y + #lines * 18 + 16
	local half = math.floor((CONTENT - 6) / 2)
	press(body, L("TERIMA", "ACCEPT"), 0, y, half, 34, GOOD, function() table.insert(jobs, function() decide(true) end) end)
	press(body, L("TOLAK", "REJECT"), half + 6, y, half, 34, BAD, function() table.insert(jobs, function() decide(false) end) end)
	return y + 40
end

function views.Upgrade()
	local f = row(0, 36)
	line(f, L("Upgrade otomatis (item yang dicentang)", "Auto upgrade (ticked items)"), 10, 9, 260, 13)
	switch(f, CONTENT - 60, 5, data.opts.autoUpgrade, function()
		data.opts.autoUpgrade = not data.opts.autoUpgrade
		save()
	end)
	local y = 40
	local ids = sortedIds()
	local function cycle(delta)
		local at = table.find(ids, data.opts.room) or 0
		data.opts.room = ids[(at + delta) % (#ids + 1)] or 0
	end
	y = stepper(y, L("Kamar", "Room"), data.opts.room == 0 and L("Semua", "All") or tostring(data.opts.room),
		function() cycle(-1) end, function() cycle(1) end)
	y = stepper(y, L("Target level (otomatis)", "Target level (auto)"), tostring(data.opts.target),
		function() data.opts.target = math.max(1, data.opts.target - 1) end,
		function() data.opts.target = math.min(99, data.opts.target + 1) end)
	local room = state.rooms[data.opts.room]
	for _, item in ipairs(ITEMS) do
		local r = row(y, 36)
		local level = room and room.Items and room.Items[item]
		local price = level and data.prices[item .. "@" .. level]
		press(r, data.upgradeItems[item] and "[x]" or "[ ]", 6, 5, 34, 26, data.upgradeItems[item] and ACCENT or PANEL,
			function()
				data.upgradeItems[item] = not data.upgradeItems[item] or nil
				save()
			end)
		line(r, tr(word(item)) .. (level and ("  Lv " .. level) or ""), 48, 9, 130, 13)
		if level then
			line(r, price and money(price) or "-", 180, 9, CONTENT - 250, 12, price and GOOD or SUB)
			press(r, L("BELI", "BUY"), CONTENT - 60, 5, 52, 26, ACCENT, function()
				table.insert(jobs, function()
					if not upgrade(room.Id, item) then note(T("Upgrade " .. word(item).id .. " tidak berubah", "Upgrade " .. word(item).en .. " did not change"), false) end
				end)
			end)
		end
		y = y + 40
	end
	return y
end

function views.Bangun()
	local y = stepper(0, L("Sisakan uang (+upgrade)", "Reserve (+upgrade)"), money(data.opts.reserve),
		function() data.opts.reserve = math.max(0, data.opts.reserve - 100000) end,
		function() data.opts.reserve = data.opts.reserve + 100000 end)
	for _, category in ipairs(CATEGORIES) do
		local label, flag = category[2], category[3]
		local r = row(y, 36)
		line(r, tr(label), 10, 9, 220, 13)
		switch(r, CONTENT - 60, 5, data.flags[flag], function()
			data.flags[flag] = not data.flags[flag]
			save()
		end)
		y = y + 40
	end
	local owned, missing = {}, {}
	for _, name in ipairs(FACILITIES) do table.insert(state.facilities[name] == true and owned or missing, tr(word(name))) end
	y = info(y, L("Punya: ", "Owned: ") .. (#owned > 0 and table.concat(owned, ", ") or "-"))
	y = info(y, L("Belum: ", "Missing: ") .. (#missing > 0 and table.concat(missing, ", ") or "-"))
	for _, lot in ipairs(sortedLots()) do
		y = info(y, L("Petak ", "Plot ") .. tostring(lot.Id) .. L(": parkir ", ": parking ") .. tostring(lot.Parking) .. L(", taman ", ", garden ") .. tostring(lot.Garden)
			.. ", laundry " .. tostring(lot.Laundry))
	end
	return y
end

function views.Kamar()
	local y = stepper(0, L("Cara ke kamar", "Travel to rooms"), tr(MOVE_NAMES[data.opts.move]),
		function() data.opts.move = (data.opts.move - 2) % 3 + 1 end,
		function() data.opts.move = data.opts.move % 3 + 1 end)
	y = info(y, findPlot() and (L("Kost: ", "Plot: ") .. plot.model.Name)
		or L("Kost belum dipilih: tekan tombol di bawah", "No plot yet: press the button below"))
	local halfK = math.floor((CONTENT - 6) / 2)
	press(body, L("INI KOST SAYA", "THIS IS MY PLOT"), 0, y, halfK, 30, ACCENT, function()
		local found = claimHere()
		local ok = found ~= nil and found.base ~= nil
		note(ok and T("Kost dipilih: " .. found.model.Name, "Plot selected: " .. found.model.Name)
			or T("Gagal: berdiri di lantai kost dulu", "Failed: stand on your plot floor"), ok)
		if ok then dewa.autoScanSpots(false) end
	end)
	press(body, L("AUTO-SCAN SPOT", "AUTO-SCAN SPOTS"), halfK + 6, y, halfK, 30, ACCENT2, function()
		local n = dewa.autoScanSpots(true)
		if n == 0 then note(T("Tidak ada spot kamar baru yang cocok otomatis", "No new room spots matched automatically")) end
	end)
	y = y + 36
	for _, id in ipairs(sortedIds()) do
		local tenant = tenantOf(id)
		local r = row(y, 42)
		local about, color = L("Kosong", "Empty"), SUB
		if tenant then
			about, color = tostring(tenant.Name), TEXT
			if tenant.Due then about, color = about .. L(" - jatuh tempo", " - rent due"), WARN end
			if tenant.Broken then about, color = about .. " - " .. tr(word(tenant.Broken)), BAD end
		end
		line(r, L("Kamar ", "Room ") .. id .. (data.spotsRel[tostring(id)] and L("  (ikut kost)", "  (follows plot)") or (hasSpot(id) and L("  (sesi ini)", "  (this session)") or "")), 10, 4, CONTENT - 180, 13)
		line(r, about, 10, 21, CONTENT - 180, 11, color)
		press(r, L("SIMPAN POSISI", "SAVE SPOT"), CONTENT - 168, 8, 104, 26, hasSpot(id) and PANEL or ACCENT, function()
			local ok, follows = saveSpot(id)
			note(not ok and T("Karakter tidak ada", "No character")
				or follows and T("Kamar " .. id .. " disimpan, ikut pindah kalau kost pindah", "Room " .. id .. " saved, follows your plot")
				or T("Kamar " .. id .. " disimpan untuk sesi ini saja (kost tidak terdeteksi)", "Room " .. id .. " saved for this session only (plot not detected)"), ok)
		end)
		press(r, L("PERGI", "GO"), CONTENT - 60, 8, 52, 26, PANEL, function() table.insert(jobs, function() goTo(id) end) end)
		y = y + 46
	end
	return y
end

local function isPointer(input)
	return input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch
end

local universal = (function()
	local RunService = game:GetService("RunService")
	local GuiService = game:GetService("GuiService")
	local Lighting = game:GetService("Lighting")
	local STICK_BIND = "KostAutoStick"
	local LIGHT = { Brightness = 2, GlobalShadows = false, FogEnd = 100000,
		Ambient = Color3.fromRGB(180, 180, 180), OutdoorAmbient = Color3.fromRGB(180, 180, 180) }

	local editing = false
	local stickInput, jumpInput, dragPad
	local stickDir = Vector2.new(0, 0)
	local speeds, powers, solid, lightBefore, fovBefore = {}, {}, {}, nil, nil
	local hiddenDefaults = {}

	local padGui = make("ScreenGui", host, { Name = "KostAutoPad", ResetOnSpawn = false, DisplayOrder = 49 })
	local function circle(parent, props)
		props.BorderSizePixel = 0
		local f = make("TextButton", parent, props)
		f.Text, f.AutoButtonColor = "", false
		make("UICorner", f, { CornerRadius = UDim.new(1, 0) })
		return f
	end
	local stick = circle(padGui, { AnchorPoint = Vector2.new(0, 1), BackgroundColor3 = PANEL, Visible = false })
	local knob = circle(stick, { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.42, 0.42), BackgroundColor3 = ACCENT, Active = false })
	local jump = circle(padGui, { AnchorPoint = Vector2.new(1, 1), BackgroundColor3 = ACCENT2, Visible = false })
	local jumpText = text(jump, "JUMP", 14, TEXT, { TextXAlignment = Enum.TextXAlignment.Center })

	local function humanoid()
		local character = LocalPlayer.Character
		return character and character:FindFirstChildOfClass("Humanoid")
	end

	local function releaseStick()
		if stickInput then pcall(function() LocalPlayer:Move(Vector3.new(0, 0, 0), true) end) end
		stickInput, stickDir = nil, Vector2.new(0, 0)
		knob.Position = UDim2.fromScale(0.5, 0.5)
	end

	local function layout()
		local o = data.opts
		stick.Visible, jump.Visible = o.joy, o.jumpPad
		stick.Size = UDim2.fromOffset(o.joySize, o.joySize)
		stick.Position = UDim2.new(0, o.joyX, 1, -o.joyY)
		jump.Size = UDim2.fromOffset(o.jumpSize, o.jumpSize)
		jump.Position = UDim2.new(1, -o.jumpX, 1, -o.jumpY)
		stick.BackgroundTransparency, knob.BackgroundTransparency = o.padAlpha, o.padAlpha
		jump.BackgroundTransparency, jumpText.TextTransparency = o.padAlpha, o.padAlpha / 2
		jumpText.Text = editing and L("GESER", "DRAG") or "JUMP"
		if not o.joy then releaseStick() end
		if not o.jumpPad then jumpInput = nil end
	end

	local function aim(position)
		local radius = data.opts.joySize / 2
		local center = stick.AbsolutePosition + stick.AbsoluteSize / 2
		local dx, dy = (position.X - center.X) / radius, (position.Y - center.Y) / radius
		local length = math.sqrt(dx * dx + dy * dy)
		if length > 1 then dx, dy, length = dx / length, dy / length, 1 end
		knob.Position = UDim2.fromScale(0.5 + dx * 0.35, 0.5 + dy * 0.35)
		stickDir = length < 0.15 and Vector2.new(0, 0) or Vector2.new(dx, dy)
	end

	local function hop()
		local h = humanoid()
		if not h then return end
		h.Jump = true
		if data.opts.infJump then h:ChangeState(Enum.HumanoidStateType.Jumping) end
	end

	local function beginDrag(input, keyX, keyY, signX)
		dragPad = { input = input, from = input.Position, x = data.opts[keyX], y = data.opts[keyY],
			keyX = keyX, keyY = keyY, signX = signX }
	end

	table.insert(connections, stick.InputBegan:Connect(function(input)
		if not isPointer(input) then return end
		if editing then beginDrag(input, "joyX", "joyY", 1) return end
		stickInput = input
		aim(input.Position)
	end))
	table.insert(connections, jump.InputBegan:Connect(function(input)
		if not isPointer(input) then return end
		if editing then beginDrag(input, "jumpX", "jumpY", -1) return end
		jumpInput = input
		hop()
	end))
	table.insert(connections, UserInputService.InputChanged:Connect(function(input)
		local mouse = input.UserInputType == Enum.UserInputType.MouseMovement
		if stickInput and (input == stickInput or (mouse and stickInput.UserInputType == Enum.UserInputType.MouseButton1)) then
			aim(input.Position)
		end
		if dragPad and (input == dragPad.input or mouse) then
			local d = input.Position - dragPad.from
			data.opts[dragPad.keyX] = math.max(0, dragPad.x + d.X * dragPad.signX)
			data.opts[dragPad.keyY] = math.max(0, dragPad.y - d.Y)
			layout()
		end
	end))
	local function ended(input)
		local mouse = input.UserInputType == Enum.UserInputType.MouseButton1
		if input == stickInput or mouse then releaseStick() end
		if input == jumpInput or mouse then jumpInput = nil end
		if dragPad and (input == dragPad.input or mouse) then
			dragPad = nil
			save()
		end
	end
	table.insert(connections, UserInputService.InputEnded:Connect(ended))
	table.insert(connections, UserInputService.WindowFocusReleased:Connect(function()
		releaseStick()
		jumpInput = nil
	end))
	table.insert(connections, UserInputService.JumpRequest:Connect(function()
		local h = data.opts.infJump and humanoid()
		if h then h:ChangeState(Enum.HumanoidStateType.Jumping) end
	end))

	-- runs after the default control script so the custom stick wins while held
	pcall(function() RunService:UnbindFromRenderStep(STICK_BIND) end)
	RunService:BindToRenderStep(STICK_BIND, Enum.RenderPriority.Input.Value + 1, function()
		if stickInput then LocalPlayer:Move(Vector3.new(stickDir.X, 0, stickDir.Y), true) end
	end)

	local function hideDefault(name, hide)
		local playerGui = LocalPlayer:FindFirstChildOfClass("PlayerGui")
		local touch = playerGui and playerGui:FindFirstChild("TouchGui")
		local frame = touch and touch:FindFirstChild("TouchControlFrame")
		local control = frame and frame:FindFirstChild(name)
		if not control then return end
		if hide then
			if control.Visible then hiddenDefaults[control] = true control.Visible = false end
		elseif hiddenDefaults[control] then
			control.Visible = true
			hiddenDefaults[control] = nil
		end
	end

	local function override(store, object, property, on, value)
		if on then
			if store[object] == nil then store[object] = object[property] end
			object[property] = value
		elseif store[object] ~= nil then
			object[property] = store[object]
			store[object] = nil
		end
	end

	local function apply()
		local o = data.opts
		local touchOn = GuiService.TouchControlsEnabled ~= false
		if touchOn then
			hideDefault("DynamicThumbstickFrame", o.joy)
			hideDefault("ThumbstickFrame", o.joy)
			hideDefault("JumpButton", o.jumpPad)
		end
		local h = humanoid()
		if h then
			override(speeds, h, "WalkSpeed", o.speedOn, o.speed)
			local property = h.UseJumpPower and "JumpPower" or "JumpHeight"
			-- JumpHeight games get the equivalent height for the chosen power
			override(powers, h, property, o.powerOn, h.UseJumpPower and o.power or o.power * o.power / (2 * workspace.Gravity))
		end
		if o.bright then
			if not lightBefore then
				lightBefore = {}
				for k in pairs(LIGHT) do lightBefore[k] = Lighting[k] end
			end
			for k, v in pairs(LIGHT) do Lighting[k] = v end
		elseif lightBefore then
			for k, v in pairs(lightBefore) do Lighting[k] = v end
			lightBefore = nil
		end
		local camera = workspace.CurrentCamera
		if camera then
			if o.fovOn then
				fovBefore = fovBefore or camera.FieldOfView
				camera.FieldOfView = o.fov
			elseif fovBefore then
				camera.FieldOfView, fovBefore = fovBefore, nil
			end
		end
	end

	table.insert(connections, RunService.Heartbeat:Connect(function()
		if jumpInput then hop() end
		apply()
	end))
	table.insert(connections, RunService.Stepped:Connect(function()
		local character = LocalPlayer.Character
		if data.opts.noclip and character then
			for _, part in ipairs(character:GetDescendants()) do
				if part:IsA("BasePart") and part.CanCollide then
					solid[part] = true
					part.CanCollide = false
				end
			end
		elseif next(solid) then
			for part in pairs(solid) do part.CanCollide = true end
			table.clear(solid)
		end
	end))
	layout()

	return {
		layout = layout,
		editing = function() return editing end,
		setEditing = function(value)
			editing = value
			releaseStick()
			jumpInput, dragPad = nil, nil
			layout()
		end,
		cleanup = function()
			releaseStick()
			pcall(function() RunService:UnbindFromRenderStep(STICK_BIND) end)
			local o = data.opts
			local kept = {}
			for _, key in ipairs({ "joy", "jumpPad", "speedOn", "powerOn", "bright", "fovOn", "noclip" }) do
				kept[key], o[key] = o[key], false
			end
			pcall(apply)
			for part in pairs(solid) do part.CanCollide = true end
			for key, value in pairs(kept) do o[key] = value end
			padGui:Destroy()
		end,
	}
end)()

local function toggle(y, label, key)
	local r = row(y, 36)
	line(r, label, 10, 9, CONTENT - 80, 13)
	switch(r, CONTENT - 60, 5, data.opts[key], function()
		data.opts[key] = not data.opts[key]
		universal.layout()
		if dewa.updateBadge then dewa.updateBadge() end
		save()
	end)
	return y + 40
end

local function adjust(y, label, key, step, low, high)
	local function set(delta)
		data.opts[key] = math.clamp(data.opts[key] + delta, low, high)
		universal.layout()
	end
	return stepper(y, label, string.format("%g", math.floor(data.opts[key] * 100 + 0.5) / 100),
		function() set(-step) end, function() set(step) end)
end

function views.Karakter()
	local y = toggle(0, L("Joystick kustom", "Custom joystick"), "joy")
	y = toggle(y, L("Tombol lompat kustom", "Custom jump button"), "jumpPad")
	local editing = universal.editing()
	press(body, editing and L("SELESAI ATUR POSISI", "DONE MOVING") or L("ATUR POSISI (geser tombol)", "MOVE BUTTONS (drag)"),
		0, y, CONTENT, 30, editing and GOOD or ACCENT, function() universal.setEditing(not universal.editing()) end)
	y = y + 36
	y = adjust(y, L("Ukuran joystick", "Joystick size"), "joySize", 10, 80, 260)
	y = adjust(y, L("Ukuran tombol lompat", "Jump button size"), "jumpSize", 10, 50, 180)
	y = adjust(y, L("Transparansi tombol", "Button transparency"), "padAlpha", 0.05, 0, 0.8)
	press(body, L("Reset posisi & ukuran", "Reset position & size"), 0, y, CONTENT, 30, PANEL, function()
		local o = data.opts
		o.joySize, o.joyX, o.joyY, o.jumpSize, o.jumpX, o.jumpY, o.padAlpha = 140, 30, 30, 80, 30, 40, 0.35
		universal.layout()
		save()
	end)
	y = y + 36
	y = toggle(y, L("Atur kecepatan jalan", "Override walk speed"), "speedOn")
	y = adjust(y, L("Kecepatan", "Speed"), "speed", 8, 8, 500)
	y = toggle(y, L("Atur kekuatan lompat", "Override jump power"), "powerOn")
	y = adjust(y, L("Kekuatan lompat", "Jump power"), "power", 10, 20, 500)
	y = toggle(y, L("Lompat tanpa batas", "Infinite jump"), "infJump")
	y = toggle(y, L("Tembus dinding", "Noclip"), "noclip")
	y = toggle(y, L("Terang terus", "Fullbright"), "bright")
	y = toggle(y, L("Atur sudut pandang", "Override FOV"), "fovOn")
	y = adjust(y, "FOV", "fov", 5, 20, 120)
	return y
end

local applyLayout

local function toggleAutoload(y)
	local r = row(y, 36)
	line(r, L("Autoload config", "Autoload config"), 10, 9, CONTENT - 80, 13)
	switch(r, CONTENT - 60, 5, autoload, function()
		autoload = not autoload
		if not writeConfig() then
			autoload = not autoload
			status(T("Config gagal disimpan", "Could not save config"))
		end
	end)
	return y + 40
end

function views.Log()
	local halfL = math.floor((CONTENT - 6) / 2)
	press(body, L("HAPUS LOG", "CLEAR LOG"), 0, 0, halfL, 28, PANEL, function()
		table.clear(dewa.log)
		dewa.lastLog, dewa.lastLogCount = "", 0
		note(T("Log dibersihkan", "Log cleared"))
	end)
	press(body, L("SALIN LOG", "COPY LOG"), halfL + 6, 0, halfL, 28, ACCENT, function()
		local ok = setclipboard and pcall(function() setclipboard(table.concat(dewa.log, "\n")) end)
		note(ok and T("Log disalin ke clipboard", "Log copied to clipboard")
			or T("Executor tidak mendukung clipboard", "Clipboard not supported"))
	end)
	local y = 34
	if #dewa.log == 0 then
		return info(y, L("Belum ada aktivitas tercatat", "No activity logged yet"))
	end
	for _, entry in ipairs(dewa.log) do
		local r = row(y, 24)
		line(r, entry, 8, 3, CONTENT - 16, 10, TEXT)
		y = y + 27
	end
	return y
end

function views.Setelan()
	local language = row(0, 36)
	line(language, L("Bahasa", "Language"), 10, 9, 190, 13)
	press(language, L("Indonesia", "English"), CONTENT - 108, 5, 100, 26, ACCENT, function()
		data.opts.lang = L("en", "id")
		save()
	end)
	local y = toggle(40, L("Anti-AFK (tidak ditendang)", "Anti-AFK"), "antiAfk")
	y = toggle(y, L("Auto-rejoin saat disconnect", "Auto-rejoin on disconnect"), "autoRejoin")
	y = toggle(y, L("HUD badge melayang", "Floating HUD badge"), "hudBadge")
	y = toggle(y, L("Auto-retry fails (30 dtk)", "Auto-retry fails (30s)"), "autoRetry")
	y = toggle(y, L("Auto-scan posisi kamar", "Auto-scan room spots"), "autoSpot")
	y = toggle(y, L("Urutkan beli/upgrade termurah (ROI)", "Sort buy/upgrade cheapest (ROI)"), "roiSort")
	y = toggle(y, L("Pelamar ketat (tahan jika ragu)", "Strict applicants (hold if unsure)"), "strictPelamar")
	y = toggle(y, L("Pelamar berhenti jika salah", "Stop applicants on wrong"), "pelamarSafe")
	y = stepper(y, L("Maks upgrade / siklus", "Max upgrades / cycle"), tostring(data.opts.maxUpgradesPerCycle),
		function() data.opts.maxUpgradesPerCycle = math.max(1, data.opts.maxUpgradesPerCycle - 1) end,
		function() data.opts.maxUpgradesPerCycle = math.min(20, data.opts.maxUpgradesPerCycle + 1) end)
	y = stepper(y, L("Jeda antar kirim (detik)", "Delay between calls (s)"), string.format("%.2f", data.opts.gap),
		function() data.opts.gap = math.max(0, data.opts.gap - 0.01) end,
		function() data.opts.gap = math.min(0.5, data.opts.gap + 0.01) end)
	press(body, L("Coba lagi yang ditunda", "Retry delayed actions"), 0, y, CONTENT, 30, CARD, function() table.clear(fails) end)
	y = y + 36
	y = toggleAutoload(y)
	local half = math.floor((CONTENT - 6) / 2)
	press(body, L("SIMPAN CONFIG", "SAVE CONFIG"), 0, y, half, 30, ACCENT, function()
		local ok = writeConfig()
		note(ok and T("Config disimpan", "Config saved") or T("Config gagal disimpan", "Could not save config"), ok)
		status(ok and T("Config disimpan", "Config saved") or T("Config gagal disimpan", "Could not save config"))
	end)
	press(body, L("MUAT CONFIG", "LOAD CONFIG"), half + 6, y, half, 30, PANEL, function()
		local config = readJson(CONFIG_FILE)
		if config then
			applyConfig(config)
			applyLayout()
		end
		status(config and T("Config dimuat", "Config loaded") or T("Config belum ada", "No config yet"))
	end)
	y = y + 36
	press(body, L("RESET KE AWAL", "RESET TO DEFAULTS"), 0, y, CONTENT, 30, PANEL, function()
		resetConfig()
		applyLayout()
		status(T("Setelan direset", "Settings reset"))
	end)
	y = y + 36
	y = info(y, L("Tombol PC: P jeda, H sembunyikan, End tutup", "PC keys: P pause, H hide, End close"))
	return y
end

local refreshPause

local function render()
	dirty = false
	local scroll = body.CanvasPosition
	for _, child in ipairs(body:GetChildren()) do child:Destroy() end
	for name, tab in pairs(tabs) do
		tab.BackgroundColor3 = name == page and ACCENT or CARD
		tab.Text = tr(PAGE_TITLES[name])
	end
	refreshPause()
	body.CanvasSize = UDim2.fromOffset(0, views[page]() + 4)
	body.CanvasPosition = scroll
	footer.Text = (paused and L("DIJEDA | ", "PAUSED | ") or "") .. tr(statusText)
end

local SPACING = { 81, 99, 121, 111, 133, 144 }
local function headerCaption()
	local out = {}
	for i = 1, #KERNING + #SPACING do
		local source = i % 2 == 1 and KERNING or SPACING
		out[i] = string.char(source[math.floor((i + 1) / 2)] - 5 * (i - 1) - 11)
	end
	return table.concat(out)
end

local accentLabel
local function decorate()
	local caption = headerCaption()
	if accentLabel and accentLabel.Parent == header and accentLabel.Text == caption and accentLabel.Visible then return end
	if accentLabel then accentLabel:Destroy() end
	accentLabel = text(header, caption, 21, rgb(255, 255, 255), {
		Position = UDim2.fromOffset(116, 0), Size = UDim2.fromOffset(W - 270, 40), Font = Enum.Font.GrenzeGotisch,
		TextXAlignment = Enum.TextXAlignment.Center,
	})
	make("UIGradient", accentLabel, { Color = ColorSequence.new(ACCENT2, ACCENT) })
end
decorate()

local ICON = {
	{ 14, 24, 28, 24, 12, 70, 52, 140 },
	{ 19, 28, 18, 15, 7, 8, 8, 14 },
	{ 22, 33, 5, 3, 1, 60, 255, 150 },
	{ 29, 33, 5, 3, 1, 60, 255, 150 },
	{ 11, 42, 34, 10, 5, 70, 52, 140 },
	{ 17, 45, 22, 9, 2, 40, 44, 62 },
	{ 26, 48, 4, 3, 1, 60, 255, 150 },
	{ 29, 4, 6, 4, 2, 126, 105, 255 },
	{ 26, 7, 8, 5, 2, 126, 105, 255 },
	{ 23, 11, 12, 5, 1, 126, 105, 255 },
	{ 20, 15, 17, 5, 1, 126, 105, 255 },
	{ 17, 19, 22, 4, 1, 232, 92, 190 },
	{ 10, 22, 36, 5, 3, 126, 105, 255 },
	{ 26, 13, 4, 4, 2, 255, 220, 90 },
	{ 40, 9, 3, 3, 2, 255, 220, 90 },
	{ 13, 11, 2, 2, 1, 255, 220, 90 },
}

local bubble
local function setHidden(hidden)
	window.Visible, bubble.Visible = not hidden, hidden
end
local bubbleInput, bubbleFrom, bubbleBase, bubbleMoved
bubble = press(gui, "", data.opts.bx, data.opts.by, 56, 56, BG, function()
	if not bubbleMoved then setHidden(false) end
end)
round(bubble, 28)
make("UIStroke", bubble, { Color = ACCENT2, Thickness = 2, ApplyStrokeMode = Enum.ApplyStrokeMode.Border })
for _, s in ipairs(ICON) do
	local part = make("Frame", bubble, { Position = UDim2.fromOffset(s[1], s[2]), Size = UDim2.fromOffset(s[3], s[4]),
		BackgroundColor3 = rgb(s[6], s[7], s[8]), BorderSizePixel = 0 })
	round(part, s[5])
end
bubble.Visible = false

local pauseButton
refreshPause = function()
	pauseButton.Text = paused and L("LANJUT", "RESUME") or L("JEDA", "PAUSE")
end
local function togglePause()
	paused = not paused
	refreshPause()
	status(paused and T("Dijeda", "Paused") or T("Jalan", "Running"))
end
pauseButton = press(header, "JEDA", W - 148, 7, 58, 26, CARD, togglePause)
press(header, "-", W - 84, 7, 34, 26, CARD, function() setHidden(true) end)

local function stop()
	if not running then return end
	save()
	running, catching = false, false
	universal.cleanup()
	for _, c in ipairs(connections) do c:Disconnect() end
	dewa.badgeGui:Destroy()
	gui:Destroy()
	env.KostAuto = nil
end
press(header, "X", W - 44, 7, 34, 26, BAD, stop)

local dragStart, windowStart, heldSince, dragInput
table.insert(connections, UserInputService.InputBegan:Connect(function(input)
	if isPointer(input) then heldSince = os.clock() end
end))
table.insert(connections, header.InputBegan:Connect(function(input)
	if isPointer(input) then dragStart, windowStart, dragInput = input.Position, window.Position, input end
end))
table.insert(connections, UserInputService.InputChanged:Connect(function(input)
	if not dragStart then return end
	if input ~= dragInput and input.UserInputType ~= Enum.UserInputType.MouseMovement then return end
	local d = input.Position - dragStart
	window.Position = UDim2.new(windowStart.X.Scale, windowStart.X.Offset + d.X, windowStart.Y.Scale, windowStart.Y.Offset + d.Y)
end))
table.insert(connections, UserInputService.InputEnded:Connect(function(input)
	if isPointer(input) then heldSince = nil end
	if input == dragInput or input.UserInputType == Enum.UserInputType.MouseButton1 then dragStart, dragInput = nil, nil end
end))
table.insert(connections, UserInputService.InputBegan:Connect(function(input, processed)
	if processed then return end
	if input.KeyCode == Enum.KeyCode.P then togglePause()
	elseif input.KeyCode == Enum.KeyCode.H then setHidden(window.Visible)
	elseif input.KeyCode == Enum.KeyCode.End then stop() end
end))

local function placeBubble(x, y)
	local view = gui.AbsoluteSize
	if view and view.X > 60 and view.Y > 60 then
		x, y = math.clamp(x, 0, view.X - 56), math.clamp(y, 0, view.Y - 56)
	end
	data.opts.bx, data.opts.by = x, y
	bubble.Position = UDim2.fromOffset(x, y)
end
table.insert(connections, bubble.InputBegan:Connect(function(input)
	if not isPointer(input) then return end
	bubbleInput, bubbleFrom, bubbleMoved = input, input.Position, false
	bubbleBase = { data.opts.bx, data.opts.by }
end))
table.insert(connections, UserInputService.InputChanged:Connect(function(input)
	if not bubbleInput then return end
	if input ~= bubbleInput and input.UserInputType ~= Enum.UserInputType.MouseMovement then return end
	local dx, dy = input.Position.X - bubbleFrom.X, input.Position.Y - bubbleFrom.Y
	if math.abs(dx) + math.abs(dy) > 8 then bubbleMoved = true end
	if bubbleMoved then placeBubble(bubbleBase[1] + dx, bubbleBase[2] + dy) end
end))
table.insert(connections, UserInputService.InputEnded:Connect(function(input)
	if not bubbleInput or not isPointer(input) then return end
	bubbleInput = nil
	if bubbleMoved then save() end
end))

applyLayout = function()
	universal.layout()
	placeBubble(data.opts.bx, data.opts.by)
end

table.insert(connections, Changed.OnClientEvent:Connect(merge))
table.insert(connections, LocalPlayer.Idled:Connect(function()
	if not data.opts.antiAfk then return end
	pcall(function()
		local virtual = game:GetService("VirtualUser")
		virtual:CaptureController()
		virtual:ClickButton2(Vector2.new(0, 0))
	end)
end))

local function fit()
	local camera = workspace.CurrentCamera
	local view = camera and camera.ViewportSize
	if view and view.X > 50 then
		zoom.Scale = math.clamp(math.min((view.X - 16) / W, (view.Y - 16) / H), 0.45, 1.15)
		local bw = math.max(180, math.min(390, view.X - 20))
		dewa.badgeFrame.Size = UDim2.fromOffset(bw, 26)
		dewa.badgeText.Size = UDim2.fromOffset(bw - 16, 26)
	end
end

function dewa.tryRejoin(reason)
	if dewa.rejoining or not running or not data.opts.autoRejoin then return end
	dewa.rejoining = true
	note(T("Terputus (" .. tostring(reason) .. "), auto-rejoin...", "Disconnected (" .. tostring(reason) .. "), rejoining..."))
	task.spawn(function()
		task.wait(1.5)
		local tp = game:GetService("TeleportService")
		local ok = pcall(function()
			if game.JobId and game.JobId ~= "" then
				tp:TeleportToPlaceInstance(game.PlaceId, game.JobId, LocalPlayer)
			else
				tp:Teleport(game.PlaceId, LocalPlayer)
			end
		end)
		if not ok then
			pcall(function() tp:Teleport(game.PlaceId, LocalPlayer) end)
		end
		task.wait(10)
		dewa.rejoining = false
	end)
end

pcall(function()
	local guiSvc = game:GetService("GuiService")
	table.insert(connections, guiSvc.ErrorMessageChanged:Connect(function(msg)
		if msg and msg ~= "" then dewa.tryRejoin(msg) end
	end))
end)
pcall(function()
	local tpSvc = game:GetService("TeleportService")
	table.insert(connections, tpSvc.TeleportInitFailed:Connect(function(player, result, msg)
		if player == LocalPlayer and running and data.opts.autoRejoin then
			dewa.pushLog(T("Rejoin gagal (" .. tostring(result.Name) .. "), fallback server publik",
				"Rejoin failed (" .. tostring(result.Name) .. "), trying public server"))
			dewa.rejoining = false
			task.delay(2, function()
				if running and data.opts.autoRejoin then
					pcall(function() tpSvc:Teleport(game.PlaceId, LocalPlayer) end)
				end
			end)
		end
	end))
end)
task.spawn(function()
	pcall(function()
		local promptGui = game:GetService("CoreGui"):WaitForChild("RobloxPromptGui", 5)
		local overlay = promptGui and promptGui:WaitForChild("promptOverlay", 5)
		if overlay and running then
			table.insert(connections, overlay.ChildAdded:Connect(function(child)
				if child.Name == "ErrorPrompt" then dewa.tryRejoin("ErrorPrompt") end
			end))
		end
	end)
end)

env.KostAuto = {
	stop = stop, state = state, data = data, merge = merge, judge = judge, plan = plan,
	runCycle = dewa.runFullCycle, applyPreset = dewa.applyPreset, autoScanSpots = dewa.autoScanSpots, log = dewa.log,
	show = function(name) page = name render() end,
}

note(T("KOST DEWA Ultimate v2 siap (preset: " .. (dewa.activePreset() or "custom") .. ")",
	"KOST DEWA Ultimate v2 ready (preset: " .. (dewa.activePreset() or "custom") .. ")"))

task.spawn(function()
	while running do
		wake = false
		local ok, worked = pcall(tick)
		if not ok then
			status(T("Error: " .. tostring(worked), "Error: " .. tostring(worked)))
			dewa.pushLog(T("Error tick: " .. tostring(worked), "Tick error: " .. tostring(worked)))
		end
		if ok and worked then
			task.wait()
		else
			local untilTime = os.clock() + 0.08
			repeat task.wait() until wake or os.clock() >= untilTime or not running
		end
	end
end)
task.spawn(function()
	while running do
		catchThief()
		task.wait(0.05)
	end
end)
task.spawn(function()
	local ticks = 0
	while running do
		task.wait(30)
		ticks = ticks + 1
		if data.opts.autoRetry then
			for key, entry in pairs(fails) do
				if not entry.buy then fails[key] = nil end
			end
		end
		if data.opts.autoSpot then pcall(dewa.autoScanSpots, false) end
		if ticks % 4 == 0 then
			table.clear(repeats)
			table.clear(warned)
		end
	end
end)
task.spawn(function()
	local drawnAt = 0
	while running do
		local holding = heldSince and os.clock() - heldSince < 5
		if dirty and not holding and window.Visible and os.clock() - drawnAt >= 0.5 then
			drawnAt = os.clock()
			local ok, err = pcall(render)
			if not ok then footer.Text = "UI error: " .. tostring(err) end
		end
		pcall(dewa.updateBadge)
		fit()
		decorate()
		task.wait(0.25)
	end
end)
