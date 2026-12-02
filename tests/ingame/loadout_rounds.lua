--[[
    Loose rounds and loadouts, in the real engine (GLuaTest, dedicated test server, DarkRP). Run:
    supermarket/tools devkit/gmodtest.py test loadout
    The reserve is the boxes once he holds a box of that ammunition. Rounds he had outside boxes (a
    loadout's: Sandbox's spawn ammunition, a DarkRP job's) used to vanish then (45 loose + a box of 20
    left 20), and every later loadout's rounds of that type were erased at once (a cop who once picked
    up pistol rounds spawned without his job's). Now they are his loadout reserve (I.AdoptLooseRounds,
    sv_containers.lua): no item (no room, nothing to drop, store, split or loot), counted once whatever
    brings the first box, used before his boxes, gone at death and at a job change, never saved; while
    DarkRP binds job items, counted only with a weapon the job gives. A loadout tops up to the reserve it
    sets, counting everything he holds.
--]]
local I = AdvInv
local AMMO = "Pistol"

local function testBot(name)
    for _, p in ipairs(player.GetBots()) do
        if p:Nick() == name then
            if not p:Alive() then p:Spawn() end
            return p
        end
    end
    return player.CreateNextBot(name)
end

-- (DarkRP's default binds job items: dropspawnedweapons false. The suite counts with them free, and
-- the cases about bound job items set it themselves; the server's values are put back after.)
local serverDSW, serverKeep
local function reset(p)
    if GAMEMODE and GAMEMODE.Config then
        if serverDSW == nil then serverDSW, serverKeep = GAMEMODE.Config.dropspawnedweapons, GAMEMODE.Config.keepPickedUp end
        GAMEMODE.Config.dropspawnedweapons = true
        GAMEMODE.Config.keepPickedUp = serverKeep
    end
    if not p:Alive() then p:Spawn() end
    I.Clear(p)
    p:StripWeapons()
    p:StripAmmo()
    for _, cont in ipairs(I.PLAYER_CONTAINERS) do I.Set(p, cont, {}) end
    p.AdvInvAmmoTypes, p.AdvInvLoose, p.AdvInvLoadoutRounds, p.AdvInvUseDelay, p.AdvInvLoadoutUntil = nil, nil, nil, 0, nil
    I.SyncAmmo(p)
end

-- rounds of that ammunition in boxes in his containers (and how many boxes are job items)
local function boxes(p, ammo)
    ammo = ammo or AMMO
    local n, job = 0, 0
    for _, cont in ipairs(I.PLAYER_CONTAINERS) do
        for _, it in ipairs(I.Get(p, cont)) do
            local info = I.Info(it.id, it.c)
            if info.isBox and info.ammo and string.lower(info.ammo) == string.lower(ammo) then
                n = n + (it.r or 0)
                if it.j then job = job + 1 end
            end
        end
    end
    return n, job
end

local function loadout(p, ammo) return I.LoadoutRounds(p, ammo or AMMO) end

-- the functions one after the other, each `gap` seconds after the last; then fin
local function steps(list, gap, fin)
    local i = 0
    local function nextStep()
        i = i + 1
        if not list[i] then return fin() end
        list[i]()
        timer.Simple(gap, nextStep)
    end
    nextStep()
end

-- a weapon whose give brings 60 reserve rounds (DefaultClip above ClipSize)
weapons.Register({
    Base = "weapon_base", PrintName = "zz_test_loadgun", HoldType = "pistol", Slot = 1, Spawnable = false,
    ViewModel = "models/weapons/c_pistol.mdl", WorldModel = "models/weapons/w_pistol.mdl",
    Primary = { ClipSize = 10, DefaultClip = 70, Automatic = false, Ammo = AMMO },
    Secondary = { ClipSize = -1, DefaultClip = -1, Automatic = false, Ammo = "none" },
}, "zz_test_loadgun")
-- a job's weapon of the suite's ammunition (no inventory item)
weapons.Register({
    Base = "weapon_base", PrintName = "zz_test_jobgun", HoldType = "pistol", Slot = 1, Spawnable = false,
    ViewModel = "models/weapons/c_pistol.mdl", WorldModel = "models/weapons/w_pistol.mdl",
    Primary = { ClipSize = 30, DefaultClip = 0, Automatic = false, Ammo = AMMO },
    Secondary = { ClipSize = -1, DefaultClip = -1, Automatic = false, Ammo = "none" },
}, "zz_test_jobgun")
-- a weapon loading its magazine from the reserve as it is given (an ArcCW auto reload)
weapons.Register({
    Base = "weapon_base", PrintName = "zz_test_autoload", HoldType = "pistol", Slot = 1, Spawnable = false,
    ViewModel = "models/weapons/c_pistol.mdl", WorldModel = "models/weapons/w_pistol.mdl",
    Primary = { ClipSize = 10, DefaultClip = 0, Automatic = false, Ammo = AMMO },
    Secondary = { ClipSize = -1, DefaultClip = -1, Automatic = false, Ammo = "none" },
    Equip = function(self, owner)
        local n = math.min(10, owner:GetAmmoCount(AMMO))
        owner:RemoveAmmo(n, AMMO)
        self:SetClip1(n)
    end,
}, "zz_test_autoload")

-- a weapon whose method runs another player's loadout (a cop's unarrest stick, a medic's defibrillator)
weapons.Register({
    Base = "weapon_base", PrintName = "zz_test_releaser", HoldType = "melee", Slot = 0, Spawnable = false,
    ViewModel = "models/weapons/c_stunstick.mdl", WorldModel = "models/weapons/w_stunbaton.mdl",
    Primary = { ClipSize = -1, DefaultClip = -1, Automatic = false, Ammo = "none" },
    Secondary = { ClipSize = -1, DefaultClip = -1, Automatic = false, Ammo = "none" },
    Release = function(self, target)
        gamemode.Call("PlayerLoadout", target)
    end,
}, "zz_test_releaser")
-- a rifle with an underbarrel launcher (its round in Clip2)
weapons.Register({
    Base = "weapon_base", PrintName = "zz_test_ubgl", HoldType = "ar2", Slot = 2, Spawnable = false,
    ViewModel = "models/weapons/c_smg1.mdl", WorldModel = "models/weapons/w_smg1.mdl",
    Primary = { ClipSize = 30, DefaultClip = 0, Automatic = true, Ammo = AMMO },
    Secondary = { ClipSize = 1, DefaultClip = 0, Automatic = false, Ammo = "SMG1_Grenade" },
}, "zz_test_ubgl")

local function front(p, class)
    local ent = ents.Create(class)
    ent:SetPos(p:GetPos() + p:GetForward() * 35 + Vector(0, 0, 25))
    ent:Spawn()
    ent:Activate()
    return ent
end

-- 45 loose rounds (a loadout's), then `act` brings the first box(es) of that type: the reserve is want,
-- 45 of it his loadout reserve, the rest boxes
local function firstBox(name, act, want, ammo)
    ammo = ammo or AMMO
    return {
        name = name, async = true, timeout = 10,
        func = function()
            local p = testBot("ais_bot1")
            reset(p)
            steps({
                function() end,
                function() p:SetAmmo(45, ammo) end,
                function() act(p) end,
                function() end,
            }, 0.2, function()
                I.SyncAmmo(p)
                local n, job = boxes(p, ammo)
                expect(p:GetAmmoCount(ammo)).to.equal(want)
                expect(loadout(p, ammo)).to.equal(45)
                expect(n).to.equal(want - 45)
                expect(job).to.equal(0) -- (no item for the loadout's rounds)
                reset(p)
                done()
            end)
        end,
    }
end

local cases = {
    firstBox("loose rounds kept when the first box is an HL2 box taken with Use (45 + 20)", function(p)
        local box = front(p, "item_ammo_pistol")
        hook.Run("PlayerUse", p, box)
    end, 45 + I.Info(AdvInv.ClassID.advinv_ammo_pistol).boxRounds),
    firstBox("loose rounds kept, counted once, when a gain is made boxes (another addon's entity: 45 + 13)", function(p)
        I.GainsToBoxes(p, function() p:GiveAmmo(13, AMMO, true) end)
    end, 58),
    firstBox("loose rounds kept, counted once, when ammo is taken the game's way (45 + 20)", function(p)
        I.AllowAmmoGain(p, AMMO)
        p:GiveAmmo(20, AMMO, true)
    end, 65),
    firstBox("loose rounds kept when a magazine is unloaded into boxes (45 + 12)", function(p)
        I.GiveRounds(p, AMMO, 12)
    end, 57),
    {
        name = "loose rounds kept, counted once, with a CW 2.0 caliber kit (its Use is wrapped)",
        when = function() return scripted_ents.GetStored("cw_ammo_545x39") ~= nil end,
        async = true, timeout = 10,
        func = function()
            local p = testBot("ais_bot1")
            reset(p)
            local kit, ammo, amount
            steps({
                function() end,
                function()
                    kit = front(p, "cw_ammo_545x39")
                    ammo, amount = kit.Caliber, kit.ResupplyAmount
                    p:SetAmmo(45, ammo)
                end,
                function()
                    p.AmmoGiveDelay = 0
                    kit:Use(p, p, USE_ON, 1)
                end,
            }, 0.2, function()
                I.SyncAmmo(p)
                expect(p:GetAmmoCount(ammo)).to.equal(45 + amount)
                expect(loadout(p, ammo)).to.equal(45)
                expect(boxes(p, ammo)).to.equal(amount)
                if IsValid(kit) then kit:Remove() end
                reset(p)
                done()
            end)
        end,
    },
    {
        name = "a later loadout's rounds of a type in boxes are kept (control: erased before)",
        async = true, timeout = 10,
        func = function()
            local p = testBot("ais_bot1")
            reset(p)
            local right
            steps({
                function() end,
                function()
                    I.GiveRounds(p, AMMO, 20) I.SyncAmmo(p) -- (he held a box once)
                    p:Kill()
                end,
                function() p:Spawn() end,
                function()
                    p:StripAmmo()
                    p:GiveAmmo(60, AMMO, true) -- the loadout, as a gamemode gives it (strip, then give)
                    right = p:GetAmmoCount(AMMO)
                end,
                function() end,
                function() end,
            }, 0.25, function()
                I.SyncAmmo(p)
                expect(right).to.equal(60)
                expect(p:GetAmmoCount(AMMO)).to.equal(60)
                expect(loadout(p)).to.equal(60)
                expect(boxes(p)).to.equal(0)
                for b in pairs(I.Bodies or {}) do if IsValid(b) then b:Remove() end end
                reset(p)
                done()
            end)
        end,
    },
    {
        name = "rounds from nowhere outside a loadout are still taken back (a type in boxes)",
        async = true, timeout = 8,
        func = function()
            local p = testBot("ais_bot1")
            reset(p)
            steps({
                function() end,
                function() I.GiveRounds(p, AMMO, 20) I.SyncAmmo(p) end,
                function() p.AdvInvLoadoutUntil = 0 p:GiveAmmo(30, AMMO, true) end,
                function() end,
            }, 0.25, function()
                I.SyncAmmo(p)
                expect(p:GetAmmoCount(AMMO)).to.equal(20)
                expect(boxes(p)).to.equal(20)
                expect(loadout(p)).to.equal(0)
                reset(p)
                done()
            end)
        end,
    },
    {
        name = "firing uses the loadout reserve first; while DarkRP binds job items it is counted only with a weapon the job gives, never with a personal one (in a slot, even of the job's class)",
        async = true, timeout = 14,
        func = function()
            local p = testBot("ais_bot1")
            reset(p)
            local cfg = GAMEMODE.Config
            local job = RPExtraTeams and RPExtraTeams[p:Team()]
            local jobWeapons = job and job.weapons
            local function restore()
                cfg.dropspawnedweapons = true
                if job then job.weapons = jobWeapons end
            end
            steps({
                function() end,
                function()
                    p:Give("weapon_pistol", true)
                    p:SelectWeapon("weapon_pistol")
                    p:SetAmmo(45, AMMO)
                    I.GiveRounds(p, AMMO, 10) -- (adopts the 45)
                    I.SyncAmmo(p)
                end,
                function()
                    expect(p:GetAmmoCount(AMMO)).to.equal(55)
                    p:RemoveAmmo(50, AMMO) -- (fired)
                end,
                function()
                    I.SyncAmmo(p)
                    expect(loadout(p)).to.equal(0) -- (used first)
                    expect(boxes(p)).to.equal(5)
                    expect(p:GetAmmoCount(AMMO)).to.equal(5)
                    -- bound: a personal pistol does not get the loadout's rounds
                    for _, cont in ipairs(I.PLAYER_CONTAINERS) do I.Set(p, cont, {}) end
                    cfg.dropspawnedweapons = false
                    I.GiveRounds(p, AMMO, 10)
                    I.AddLoadoutRounds(p, AMMO, 30)
                    I.SyncAmmo(p)
                end,
                function()
                    expect(p:GetAmmoCount(AMMO)).to.equal(10)
                    p:RemoveAmmo(10, AMMO) -- (the personal pistol fires its 10)
                end,
                function()
                    I.SyncAmmo(p)
                    expect(boxes(p)).to.equal(0)
                    expect(loadout(p)).to.equal(30)
                    expect(p:GetAmmoCount(AMMO)).to.equal(0)
                    -- the same pistol given by the job (not an inventory item): they are its rounds
                    if job then
                        local list = {}
                        for _, w in ipairs(jobWeapons or {}) do list[#list + 1] = w end
                        list[#list + 1] = "weapon_pistol"
                        job.weapons = list
                    end
                    I.SyncAmmo(p)
                end,
                function()
                    expect(p:GetAmmoCount(AMMO)).to.equal(job and 30 or 0)
                    if job then p:RemoveAmmo(25, AMMO) end
                end,
                function()
                    I.SyncAmmo(p)
                    if job then expect(loadout(p)).to.equal(5) end
                    -- a personal copy of the job's class, in an inventory slot that is not a job's
                    p:StripWeapons()
                    local ok = I.Equip(p, I.ItemForWeaponClass("weapon_pistol", 0)) -- (its own item: advinv_hl2_pistol)
                    expect(ok).to.beTrue()
                    p:SelectWeapon("weapon_pistol")
                    I.SyncAmmo(p)
                end,
            }, 0.2, function()
                expect(I.IsJobLoadoutWeapon(p, p:GetWeapon("weapon_pistol"))).to.beFalse()
                expect(p:GetAmmoCount(AMMO)).to.equal(0)
                restore()
                reset(p)
                done()
            end)
        end,
    },
    {
        name = "the loadout reserve is no item and no farm: no room taken, not saved, gone at a job change (the reserve at once) and at death (not on the body)",
        async = true, timeout = 12,
        func = function()
            local p = testBot("ais_bot1")
            reset(p)
            local old = GetConVar("advinv_death_drop"):GetString()
            steps({
                function() RunConsoleCommand("advinv_death_drop", "3") end,
                function()
                    p:SetAmmo(256, AMMO) -- (Sandbox's spawn pistol ammo)
                    local used = I.Used(p, "Uniform")
                    I.GiveRounds(p, AMMO, 10)
                    I.SyncAmmo(p)
                    expect(loadout(p)).to.equal(256)
                    expect(p:GetAmmoCount(AMMO)).to.equal(266)
                    expect(I.Used(p, "Uniform") - used).to.equal(I.Info(AdvInv.ClassID.advinv_ammo_pistol).mass) -- (one box)
                    -- not saved
                    local raw = I.Serialize(p)
                    local data = isstring(raw) and util.JSONToTable(raw) or raw or {}
                    local saved = 0
                    for _, list in pairs(data.c or {}) do
                        for _, it in ipairs(I.UnpackItems(list)) do
                            local info = I.Info(it.id, it.c)
                            if info.isBox and info.ammo and string.lower(info.ammo) == "pistol" then saved = saved + (it.r or 0) end
                        end
                    end
                    expect(saved).to.equal(10)
                    -- a job change takes it, and the reserve follows at once
                    I.RemoveJobItems(p)
                    expect(loadout(p)).to.equal(0)
                    expect(p:GetAmmoCount(AMMO)).to.equal(10)
                    I.AddLoadoutRounds(p, AMMO, 30)
                    I.SyncAmmo(p)
                    p:Kill()
                end,
                function() end,
            }, 0.4, function()
                RunConsoleCommand("advinv_death_drop", old)
                expect(loadout(p)).to.equal(0)
                local body = p.AdvInvLastBody
                expect(IsValid(body)).to.beTrue()
                local onBody = 0
                for _, cont in ipairs(I.PLAYER_CONTAINERS) do
                    local ok, list = pcall(I.Get, body, cont)
                    for _, it in ipairs(ok and list or {}) do
                        local info = I.Info(it.id, it.c)
                        if info.isBox and info.ammo and string.lower(info.ammo) == "pistol" then onBody = onBody + (it.r or 0) end
                    end
                end
                expect(onBody).to.equal(10)
                for b in pairs(I.Bodies or {}) do if IsValid(b) then b:Remove() end end
                reset(p)
                done()
            end)
        end,
    },
    {
        name = "a DarkRP job change (strip then the job's ammo, and with keepPickedUp no strip): the job's amount, counting his own boxes, which it never eats",
        when = function() return DarkRP ~= nil and TEAM_POLICE ~= nil and RPExtraTeams and RPExtraTeams[TEAM_POLICE] ~= nil end,
        async = true, timeout = 16,
        func = function()
            local p = testBot("ais_bot1")
            reset(p)
            local job = RPExtraTeams[TEAM_POLICE]
            local oldAmmo = job.ammo
            local results = {}
            local function round(keep, nextStep)
                GAMEMODE.Config.keepPickedUp = keep
                if p:Team() ~= TEAM_CITIZEN then p:changeTeam(TEAM_CITIZEN, true, true, true) end
                timer.Simple(0.3, function()
                    for _, cont in ipairs(I.PLAYER_CONTAINERS) do I.Set(p, cont, {}) end
                    p.AdvInvLoadoutRounds = nil
                    I.GiveRounds(p, AMMO, 20) -- his own: Pistol is boxes now
                    I.AddLoadoutRounds(p, AMMO, 60) -- (the citizen loadout's)
                    I.SyncAmmo(p)
                    job.ammo = { [AMMO] = 60 }
                    p:changeTeam(TEAM_POLICE, true, true, true)
                    timer.Simple(0.5, function()
                        I.SyncAmmo(p)
                        results[#results + 1] = { team = p:Team(), boxes = boxes(p), loadout = loadout(p), reserve = p:GetAmmoCount(AMMO) }
                        nextStep()
                    end)
                end)
            end
            round(false, function()
                round(true, function()
                    job.ammo = oldAmmo
                    for _, r in ipairs(results) do
                        expect(r.team).to.equal(TEAM_POLICE)
                        expect(r.boxes).to.equal(20)
                        expect(r.loadout).to.equal(40)
                        expect(r.reserve).to.equal(60)
                    end
                    p:changeTeam(TEAM_CITIZEN, true, true, true)
                    reset(p)
                    done()
                end)
            end)
        end,
    },
    {
        name = "a loadout tops up, counting what he holds: in several gives, a respawn without a death, DarkRP's /sleep wake-up (two weapons of one type)",
        async = true, timeout = 12,
        func = function()
            local p = testBot("ais_bot1")
            reset(p)
            local function window() p.AdvInvLoadoutUntil = CurTime() + 1 end
            steps({
                function() end,
                function()
                    I.GiveRounds(p, AMMO, 1) I.SyncAmmo(p) -- (Pistol is boxes)
                    for _, cont in ipairs(I.PLAYER_CONTAINERS) do I.Set(p, cont, {}) end
                    I.SyncAmmo(p)
                    window()
                    p:StripAmmo()
                    p:GiveAmmo(30, AMMO, true) -- a loadout in two gives
                    p:GiveAmmo(30, AMMO, true)
                end,
                function()
                    I.SyncAmmo(p)
                    expect(loadout(p)).to.equal(60)
                    window() -- a respawn without a death: the same loadout again
                    p:StripAmmo()
                    p:GiveAmmo(60, AMMO, true)
                end,
                function()
                    I.SyncAmmo(p)
                    expect(loadout(p)).to.equal(60)
                    expect(p:GetAmmoCount(AMMO)).to.equal(60)
                    -- DarkRP's /sleep: everything stayed; the wake-up gives back each weapon's reserve
                    I.GiveRounds(p, AMMO, 40)
                    I.SyncAmmo(p)
                    p.Sleeping, p.WeaponsForSleep = true, {}
                    p:GetTable().BeforeSleepTeam = p:Team() -- (the same job: DarkRP gives back what he had)
                    window()
                    p:StripAmmo()
                    p:GiveAmmo(100, AMMO, true)
                    p:GiveAmmo(100, AMMO, true)
                end,
                function() end,
            }, 0.2, function()
                p.Sleeping, p.WeaponsForSleep = nil, nil
                p:GetTable().BeforeSleepTeam = nil
                I.SyncAmmo(p)
                expect(loadout(p)).to.equal(60)
                expect(boxes(p)).to.equal(40)
                expect(p:GetAmmoCount(AMMO)).to.equal(100)
                reset(p)
                done()
            end)
        end,
    },
    {
        name = "a crate setting the loose reserve lower, then a pile: counted once",
        async = true, timeout = 8,
        func = function()
            local p = testBot("ais_bot1")
            reset(p)
            steps({
                function() end,
                function() p:SetAmmo(256, AMMO) end,
                function()
                    I.GainsToBoxesOf(nil, p, function() p:SetAmmo(90, AMMO) end) -- (no box yet: stays loose)
                    I.GainsToBoxes(p, function() p:GiveAmmo(12, AMMO, true) end)
                end,
                function() end,
            }, 0.2, function()
                I.SyncAmmo(p)
                expect(loadout(p)).to.equal(90)
                expect(boxes(p)).to.equal(12)
                expect(p:GetAmmoCount(AMMO)).to.equal(102)
                reset(p)
                done()
            end)
        end,
    },
    {
        name = "job items bound: a magazine taken out of a job's weapon that is no inventory item gives his own rounds back as boxes (shots spend the job's first), the rest to the loadout reserve; a personal weapon's as boxes",
        when = function() return DarkRP ~= nil and RPExtraTeams ~= nil end,
        async = true, timeout = 12,
        func = function()
            local p = testBot("ais_bot1")
            reset(p)
            local cfg = GAMEMODE.Config
            local job = RPExtraTeams[p:Team()]
            local jobWeapons = job.weapons
            local gun
            steps({
                function() end,
                function()
                    cfg.dropspawnedweapons = false
                    local list = {}
                    for _, w in ipairs(jobWeapons or {}) do list[#list + 1] = w end
                    list[#list + 1] = "zz_test_jobgun"
                    job.weapons = list
                    I.GiveRounds(p, AMMO, 1) I.SyncAmmo(p) -- (Pistol is boxes)
                    for _, cont in ipairs(I.PLAYER_CONTAINERS) do I.Set(p, cont, {}) end
                    I.AddLoadoutRounds(p, AMMO, 10)
                    I.GiveRounds(p, AMMO, 20) -- his own
                    gun = p:Give("zz_test_jobgun") -- the job's, given by its loadout: no inventory item
                    p:SelectWeapon("zz_test_jobgun")
                end,
                function()
                    I.SyncAmmo(p)
                    expect(p:GetActiveWeapon()).to.equal(gun)
                    expect(p:GetAmmoCount(AMMO)).to.equal(30)
                    p:SetAmmo(0, AMMO) -- a magazine of 30 loaded: 10 from the loadout reserve, then 20 of his
                    gun:SetClip1(30)
                end,
                function()
                    expect(loadout(p)).to.equal(0)
                    expect(boxes(p)).to.equal(0)
                    gun:SetClip1(5) -- 25 fired: the job's 10 first, then 15 of his
                end,
                function()
                    I.AddLoadoutRounds(p, AMMO, 25) -- (a loadout again)
                    I.SyncAmmo(p)
                    expect(p:GetAmmoCount(AMMO)).to.equal(25)
                    p:SetAmmo(0, AMMO) -- 25 more from the loadout reserve: 5 of his + 25 of the job's
                    gun:SetClip1(30)
                end,
                function()
                    gun:SetClip1(0)
                    I.RoundsBack(p, gun, AMMO, 30) -- the magazine taken out
                    expect(boxes(p)).to.equal(5)
                    expect(loadout(p)).to.equal(25)
                    expect(I.Equip(p, I.ItemForWeaponClass("weapon_pistol", 0))).to.beTrue() -- a personal one
                end,
                function()
                    I.RoundsBack(p, p:GetWeapon("weapon_pistol"), AMMO, 7)
                end,
            }, 0.2, function()
                cfg.dropspawnedweapons = true
                job.weapons = jobWeapons
                expect(loadout(p)).to.equal(25)
                expect(boxes(p)).to.equal(12)
                reset(p)
                done()
            end)
        end,
    },
    {
        name = "inside the gamemode's loadout: DarkRP's /sleep wake-up takes nothing; a weapon loading its magazine pays as usual (no rounds from nowhere)",
        when = function() return DarkRP ~= nil and RPExtraTeams ~= nil end,
        async = true, timeout = 10,
        func = function()
            local p = testBot("ais_bot1")
            reset(p)
            local job = RPExtraTeams[p:Team()]
            local oldAmmo, oldWeapons = job.ammo, job.weapons
            local res = {}
            steps({
                function() end,
                function()
                    I.GiveRounds(p, AMMO, 1) I.SyncAmmo(p)
                    for _, cont in ipairs(I.PLAYER_CONTAINERS) do I.Set(p, cont, {}) end
                    I.GiveRounds(p, AMMO, 40)
                    I.AddLoadoutRounds(p, AMMO, 50)
                    I.SyncAmmo(p)
                    -- the wake-up (the same job): DarkRP spawns him, its loadout sets the job's 60
                    job.weapons, job.ammo = {}, { [AMMO] = 60 }
                    p.Sleeping, p.WeaponsForSleep = true, {}
                    p:GetTable().BeforeSleepTeam = p:Team()
                    gamemode.Call("PlayerLoadout", p)
                    p.Sleeping, p.WeaponsForSleep = nil, nil
                    p:GetTable().BeforeSleepTeam = nil
                end,
                function()
                    I.SyncAmmo(p)
                    res.sleepBoxes, res.sleepLoadout = boxes(p), loadout(p)
                    -- a job's weapon loading 10 from the reserve as it is given, in the loadout
                    p.AdvInvLoadoutRounds = nil
                    for _, cont in ipairs(I.PLAYER_CONTAINERS) do I.Set(p, cont, {}) end
                    I.GiveRounds(p, AMMO, 100)
                    I.SyncAmmo(p)
                    job.weapons, job.ammo = { "zz_test_autoload" }, nil
                    gamemode.Call("PlayerLoadout", p)
                end,
                function() end,
            }, 0.2, function()
                job.ammo, job.weapons = oldAmmo, oldWeapons
                I.SyncAmmo(p)
                local gun = p:GetWeapon("zz_test_autoload")
                local clip = IsValid(gun) and gun:Clip1() or -1
                local own, reserve = boxes(p), p:GetAmmoCount(AMMO)
                reset(p)
                expect(res.sleepBoxes).to.equal(40)
                expect(res.sleepLoadout).to.equal(50)
                expect(clip).to.equal(10)
                expect(own).to.equal(90)
                expect(reserve).to.equal(90)
                done()
            end)
        end,
    },
    {
        name = "job items bound: the first magazine a job's weapon (no inventory item) gives back, of a type he never held a box of, keeps his loose rounds",
        when = function() return DarkRP ~= nil and RPExtraTeams ~= nil end,
        async = true, timeout = 8,
        func = function()
            local p = testBot("ais_bot1")
            reset(p)
            local cfg = GAMEMODE.Config
            local job = RPExtraTeams[p:Team()]
            local jobWeapons = job.weapons
            local gun
            steps({
                function() end,
                function()
                    cfg.dropspawnedweapons = false
                    local list = {}
                    for _, w in ipairs(jobWeapons or {}) do list[#list + 1] = w end
                    list[#list + 1] = "zz_test_jobgun"
                    job.weapons = list
                    gun = p:Give("zz_test_jobgun")
                    p:SelectWeapon("zz_test_jobgun")
                    p:GiveAmmo(60, AMMO, true) -- the job's 60, loose (no box of it ever)
                end,
                function()
                    expect(p.AdvInvAmmoTypes == nil or p.AdvInvAmmoTypes[string.lower(AMMO)] == nil).to.beTrue()
                    gun:SetClip1(0)
                    I.BeginGainConversion(p) -- (as the weapon bases' wrappers do)
                    p:SetAmmo(90, AMMO) -- a magazine of 30 taken out: the reserve +30
                    I.RoundsBack(p, gun, AMMO, 30)
                    I.RoundsBack(p, gun, "Grenade", 1) -- (a grenade: never the loadout reserve's)
                    I.EndGainConversion(p, { [AMMO] = true })
                end,
            }, 0.2, function()
                I.SyncAmmo(p)
                local lr, reserve, own = loadout(p), p:GetAmmoCount(AMMO), boxes(p)
                local lrGrenade = loadout(p, "Grenade")
                cfg.dropspawnedweapons = true
                job.weapons = jobWeapons
                reset(p)
                expect(lr).to.equal(90)
                expect(reserve).to.equal(90)
                expect(own).to.equal(0)
                expect(lrGrenade).to.equal(0)
                done()
            end)
        end,
    },
    {
        name = "inside the gamemode's loadout: a job's own PlayerLoadout setting less takes none of his boxes; a weapon loading its magazine to exactly the job's amount still pays",
        when = function() return DarkRP ~= nil and RPExtraTeams ~= nil end,
        async = true, timeout = 8,
        func = function()
            local p = testBot("ais_bot1")
            reset(p)
            local job = RPExtraTeams[p:Team()]
            local oldAmmo, oldWeapons, oldLoadout = job.ammo, job.weapons, job.PlayerLoadout
            local res = {}
            steps({
                function() end,
                function()
                    I.GiveRounds(p, AMMO, 100)
                    I.SyncAmmo(p)
                    job.weapons, job.ammo = {}, nil
                    job.PlayerLoadout = function(ply) ply:SetAmmo(30, AMMO) end -- (a server's own job)
                    gamemode.Call("PlayerLoadout", p)
                    job.PlayerLoadout = oldLoadout
                end,
                function()
                    I.SyncAmmo(p)
                    res.customBoxes = boxes(p)
                    -- 100 of his own, the job's 90, a weapon loading 10 as it is given: 100 -> 90
                    job.weapons, job.ammo = { "zz_test_autoload" }, { [AMMO] = 90 }
                    gamemode.Call("PlayerLoadout", p)
                end,
                function() end,
            }, 0.2, function()
                job.ammo, job.weapons, job.PlayerLoadout = oldAmmo, oldWeapons, oldLoadout
                I.SyncAmmo(p)
                local gun = p:GetWeapon("zz_test_autoload")
                local clip = IsValid(gun) and gun:Clip1() or -1
                local own, reserve = boxes(p), p:GetAmmoCount(AMMO)
                reset(p)
                expect(res.customBoxes).to.equal(100)
                expect(clip).to.equal(10)
                expect(own).to.equal(90)
                expect(reserve).to.equal(90)
                done()
            end)
        end,
    },
    {
        name = "another player's weapon running his loadout (a cop's unarrest stick): the job's ammunition set lower takes none of his boxes",
        when = function() return DarkRP ~= nil and RPExtraTeams ~= nil end,
        async = true, timeout = 8,
        func = function()
            local p = testBot("ais_bot1")
            local cop = testBot("ais_bot2")
            reset(p)
            local job = RPExtraTeams[p:Team()]
            local oldAmmo, oldWeapons = job.ammo, job.weapons
            steps({
                function() end,
                function()
                    I.GiveRounds(p, AMMO, 100)
                    I.SyncAmmo(p)
                    job.weapons, job.ammo = {}, { [AMMO] = 60 }
                    local stick = cop:Give("zz_test_releaser")
                    stick:Release(p)
                    job.ammo, job.weapons = oldAmmo, oldWeapons
                end,
                function() end,
            }, 0.2, function()
                job.ammo, job.weapons = oldAmmo, oldWeapons
                I.SyncAmmo(p)
                local own = boxes(p)
                if IsValid(cop) then cop:StripWeapon("zz_test_releaser") end
                reset(p)
                expect(own).to.equal(100)
                done()
            end)
        end,
    },
    {
        name = "job items bound: a job's weapon taken off at a job change or a death gives its underbarrel round as a job box (gone with it), not an ordinary one",
        when = function() return DarkRP ~= nil end,
        async = true, timeout = 8,
        func = function()
            local p = testBot("ais_bot1")
            reset(p)
            local cfg = GAMEMODE.Config
            local res = {}
            steps({
                function() end,
                function()
                    cfg.dropspawnedweapons = false
                    res.equipped = I.Equip(p, { id = I.GENERIC_WEAPON, c = "zz_test_ubgl", r = 0 })
                    local cat = I.SlotOfWeaponClass(p, "zz_test_ubgl")
                    if cat then p.AdvInvJobSlot = { [cat] = true } end -- (the job's, as DarkRP's loadout puts it there)
                end,
                function()
                    local w = p:GetWeapon("zz_test_ubgl")
                    res.valid = IsValid(w)
                    if IsValid(w) then w:SetClip2(1) end
                    I.RemoveJobItems(p) -- (a job change, a death)
                end,
            }, 0.2, function()
                cfg.dropspawnedweapons = true
                local n = boxes(p, "SMG1_Grenade")
                reset(p)
                expect(res.equipped).to.beTrue()
                expect(res.valid).to.beTrue()
                expect(n).to.equal(0)
                done()
            end)
        end,
    },
    {
        name = "a job's later SetAmmo below what its weapon gave (a real DarkRP job change): the last value, not the highest",
        when = function() return DarkRP ~= nil and TEAM_POLICE ~= nil and RPExtraTeams and RPExtraTeams[TEAM_POLICE] ~= nil end,
        async = true, timeout = 12,
        func = function()
            local p = testBot("ais_bot1")
            reset(p)
            expect(GAMEMODE.AdvInvLoadoutMarked).to.beTrue()
            local job = RPExtraTeams[TEAM_POLICE]
            local oldAmmo, oldWeapons = job.ammo, job.weapons
            GAMEMODE.Config.keepPickedUp = false
            if p:Team() ~= TEAM_CITIZEN then p:changeTeam(TEAM_CITIZEN, true, true, true) end
            timer.Simple(0.3, function()
                I.GiveRounds(p, AMMO, 1) I.SyncAmmo(p)
                for _, cont in ipairs(I.PLAYER_CONTAINERS) do I.Set(p, cont, {}) end
                p.AdvInvLoadoutRounds = nil
                I.SyncAmmo(p)
                job.weapons = { "zz_test_loadgun" } -- its give: 60 reserve rounds
                job.ammo = { [AMMO] = 30 }
                p:changeTeam(TEAM_POLICE, true, true, true)
                timer.Simple(0.5, function()
                    job.ammo, job.weapons = oldAmmo, oldWeapons
                    I.SyncAmmo(p)
                    local team, lr, reserve = p:Team(), loadout(p), p:GetAmmoCount(AMMO)
                    p:changeTeam(TEAM_CITIZEN, true, true, true)
                    reset(p)
                    expect(team).to.equal(TEAM_POLICE)
                    expect(lr).to.equal(30)
                    expect(reserve).to.equal(30)
                    done()
                end)
            end)
        end,
    },
    {
        name = "a DarkRP job change with keepPickedUp and more of his own than the job gives: none of his boxes eaten",
        when = function() return DarkRP ~= nil and TEAM_POLICE ~= nil and RPExtraTeams and RPExtraTeams[TEAM_POLICE] ~= nil end,
        async = true, timeout = 12,
        func = function()
            local p = testBot("ais_bot1")
            reset(p)
            local job = RPExtraTeams[TEAM_POLICE]
            local oldAmmo = job.ammo
            GAMEMODE.Config.keepPickedUp = true
            if p:Team() ~= TEAM_CITIZEN then p:changeTeam(TEAM_CITIZEN, true, true, true) end
            timer.Simple(0.3, function()
                for _, cont in ipairs(I.PLAYER_CONTAINERS) do I.Set(p, cont, {}) end
                p.AdvInvLoadoutRounds = nil
                I.GiveRounds(p, AMMO, 100)
                I.SyncAmmo(p)
                job.ammo = { [AMMO] = 60 }
                p:changeTeam(TEAM_POLICE, true, true, true)
                timer.Simple(0.5, function()
                    job.ammo = oldAmmo
                    I.SyncAmmo(p)
                    local team, own, lr, reserve = p:Team(), boxes(p), loadout(p), p:GetAmmoCount(AMMO)
                    p:changeTeam(TEAM_CITIZEN, true, true, true)
                    reset(p)
                    expect(team).to.equal(TEAM_POLICE)
                    expect(own).to.equal(100)
                    expect(lr).to.equal(0)
                    expect(reserve).to.equal(100)
                    done()
                end)
            end)
        end,
    },
    {
        name = "DarkRP's /sleep with the job changed meanwhile: the new job's loadout is one (kept); a character load clears the loadout reserve",
        async = true, timeout = 10,
        func = function()
            local p = testBot("ais_bot1")
            reset(p)
            steps({
                function() end,
                function()
                    I.GiveRounds(p, AMMO, 1) I.SyncAmmo(p)
                    for _, cont in ipairs(I.PLAYER_CONTAINERS) do I.Set(p, cont, {}) end
                    I.SyncAmmo(p)
                    p.Sleeping, p.WeaponsForSleep = true, {}
                    p:GetTable().BeforeSleepTeam = p:Team() + 1000 -- (another job before sleeping)
                    p.AdvInvLoadoutUntil = CurTime() + 1
                    p:StripAmmo()
                    p:GiveAmmo(60, AMMO, true)
                end,
                function()
                    p.Sleeping, p.WeaponsForSleep = nil, nil
                    p:GetTable().BeforeSleepTeam = nil
                    I.SyncAmmo(p)
                    expect(loadout(p)).to.equal(60)
                    expect(p:GetAmmoCount(AMMO)).to.equal(60)
                    I.Clear(p) -- (I.Load starts with it: another character)
                    I.SyncAmmo(p)
                end,
            }, 0.2, function()
                expect(loadout(p)).to.equal(0)
                reset(p)
                done()
            end)
        end,
    },
    {
        name = "with Crunchy's piles: 45 loose rounds and a pile give 45 + the pile (the case reported)",
        when = function() return I.CrunchyActive == true and scripted_ents.GetStored("contagion_ammo_pistol") ~= nil end,
        async = true, timeout = 10,
        func = function()
            local p = testBot("ais_bot1")
            reset(p)
            local gift
            steps({
                function() end,
                function() p:SetAmmo(45, AMMO) end,
                function()
                    local pile = front(p, "contagion_ammo_pistol")
                    pile:Use(p, p, USE_ON, 1)
                    gift = boxes(p)
                end,
                function() end,
            }, 0.2, function()
                I.SyncAmmo(p)
                expect(gift).to.beBetween(7, 14)
                expect(loadout(p)).to.equal(45)
                expect(p:GetAmmoCount(AMMO)).to.equal(45 + gift)
                reset(p)
                done()
            end)
        end,
    },
}

return {
    groupName = "AIS loose rounds and loadouts",
    afterAll = function()
        for _, p in ipairs(player.GetBots()) do
            if p:Nick() == "ais_bot1" then reset(p) end
        end
        if serverDSW ~= nil and GAMEMODE and GAMEMODE.Config then
            GAMEMODE.Config.dropspawnedweapons, GAMEMODE.Config.keepPickedUp = serverDSW, serverKeep
        end
    end,
    cases = cases,
}
