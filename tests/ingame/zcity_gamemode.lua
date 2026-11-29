--[[
    AIS x Z-City's own gamemode (zcity: rounds, loadouts, coop), in the real engine (GLuaTest).
    Run on a server started in it: devkit/gmodtest.py start --gamemode zcity, then test zcity_gamemode.
    Skipped in any other gamemode (tests/ingame/zcity.lua covers Z-City's systems everywhere).
--]]
local I = AdvInv
local GUN, AMMO = "weapon_akm", "7.62x39 mm"

local function have() return I.ZC ~= nil and I.ZC.Gamemode() and weapons.GetStored(GUN) ~= nil end
local function ZC() return I.ZC end

local function testBot(name)
    for _, p in ipairs(player.GetBots()) do
        if p:Nick() == name then
            if not p:Alive() then p:Spawn() end
            return p
        end
    end
    return player.CreateNextBot(name)
end
local function strip(p)
    for _, cat in ipairs(I.WeaponCat) do if I.SlotID(p, cat) > 1 then I.TakeOff(p, cat) end end
    for cat in pairs(I.GearCat) do
        if cat ~= "Uniform" and I.SlotID(p, cat) > 1 then I.TakeOff(p, cat) end
    end
    local pockets = I.Get(p, "Uniform")
    for k = #pockets, 1, -1 do pockets[k] = nil end
end
local function oldHelmet()
    for key, class in SortedPairs(ZC().ByKey) do
        local t = scripted_ents.GetStored(class).t
        if t.AdvInvCategory == "Helmet" and util.IsValidModel(t.Model) then return key end
    end
end
local function helmetItem() return { id = I.ClassID[ZC().ByKey[oldHelmet()]], r = 0, a = 0 } end
local function gunItem() return { id = I.GENERIC_WEAPON, c = GUN, r = 30, a = 0 } end
local function slotOfGun(p) return I.SlotOfWeaponClass(p, GUN) end
local function rounds(p, ammo)
    local n = 0
    for _, cont in ipairs(I.PLAYER_CONTAINERS) do
        for _, it in ipairs(I.Get(p, cont)) do
            local info = I.Info(it.id, it.c)
            if info.isBox and isstring(info.ammo) and string.lower(info.ammo) == string.lower(ammo) then n = n + (it.r or 0) end
        end
    end
    return n
end
local function wearsHelmet(p) local key = oldHelmet() return istable(p.armors) and p.armors[ZC().Placement[key]] == key end

return {
    groupName = "AIS x Z-City gamemode",
    cases = {
        {
            name = "Z-City's pieces are items in its gamemode too (its LoadMapPoints stops the Initialize hooks)",
            when = have,
            func = function()
                expect(table.Count(ZC().ByKey)).to.beGreaterThan(15)
                expect(table.Count(ZC().EquipByClass)).to.beGreaterThan(5)
                for _, class in pairs(ZC().ByKey) do expect(I.ClassID[class]).to.exist() end
                for _, item in pairs(ZC().EquipByClass) do expect(I.ClassID[item]).to.exist() end
            end,
        },
        {
            name = "A round starts: every inventory is emptied at the next spawn",
            when = have,
            async = true,
            timeout = 4,
            func = function()
                local b = testBot("ais_bot1")
                strip(b)
                I.Equip(b, helmetItem())
                I.Equip(b, gunItem())
                hook.GetTable().ZB_PreRoundStart.AdvInv_ZCity()
                expect(b.AdvInvResetNextSpawn).to.beTrue()
                -- (Z-City kills everyone silently, then spawns them)
                b:KillSilent()
                b:Spawn()
                timer.Simple(0.5, function()
                    expect(I.SlotID(b, "Helmet")).to.equal(1)
                    expect(slotOfGun(b)).to.beNil()
                    expect(wearsHelmet(b)).to.beFalse()
                    expect(b:HasWeapon(GUN)).to.beFalse()
                    done()
                end)
            end,
        },
        {
            name = "A round starts with advinv_zcity_round_reset 0: the inventory is kept and worn again",
            when = have,
            async = true,
            timeout = 5,
            func = function()
                local cv = GetConVar("advinv_zcity_round_reset")
                local old = cv:GetInt()
                RunConsoleCommand("advinv_zcity_round_reset", "0")
                local b = testBot("ais_bot1")
                strip(b)
                timer.Simple(0.3, function()
                    I.Equip(b, helmetItem())
                    I.Equip(b, gunItem())
                    b.AdvInvResetNextSpawn = nil
                    hook.GetTable().ZB_PreRoundStart.AdvInv_ZCity()
                    expect(b.AdvInvResetNextSpawn).to.beNil()
                    b:KillSilent()
                    b:Spawn()
                    timer.Simple(0.5, function()
                        RunConsoleCommand("advinv_zcity_round_reset", tostring(old))
                        expect(I.SlotID(b, "Helmet")).toNot.equal(1)
                        expect(wearsHelmet(b)).to.beTrue()
                        expect(slotOfGun(b)).to.exist()
                        -- (the gamemode runs no PlayerLoadout: the inventory gives its weapons back)
                        expect(b:HasWeapon(GUN)).to.beTrue()
                        strip(b)
                        done()
                    end)
                end)
            end,
        },
        {
            name = "Munitions handed out as the reserve (a loadout, an ammo box) become boxes, the reserve follows them",
            when = have,
            async = true,
            timeout = 4,
            func = function()
                local b = testBot("ais_bot1")
                strip(b)
                b:RemoveAllAmmo()
                timer.Simple(0.2, function()
                    local before = rounds(b, AMMO)
                    b:GiveAmmo(45, AMMO, true)
                    timer.Simple(0.5, function()
                        expect(rounds(b, AMMO) - before).to.equal(45)
                        expect(b:GetAmmoCount(AMMO)).to.equal(rounds(b, AMMO))
                        strip(b)
                        b:RemoveAllAmmo()
                        done()
                    end)
                end)
            end,
        },
        {
            name = "Coop: the inventory saved with Z-City's save, emptied, back on the next map once, forgotten with it",
            when = function() return have() and istable(hg.CoopPersistence) end,
            async = true,
            timeout = 6,
            func = function()
                local C = hg.CoopPersistence
                local b = testBot("ais_bot1")
                strip(b)
                I.Equip(b, helmetItem())
                I.Equip(b, gunItem())
                b.armors_health = b.armors_health or {}
                C.SavePlayerData(b)
                local sid = b:SteamID()
                local key = C.PendingSave[sid] and C.PendingSave[sid].AdvInvRecord
                expect(key).to.exist()
                expect(I.Record(key)).to.exist()
                -- emptied: Z-City kills him now and gives him nothing more on this map
                expect(I.SlotID(b, "Helmet")).to.equal(1)
                expect(slotOfGun(b)).to.beNil()
                expect(b.AdvInvResetNextSpawn).to.beTrue()
                -- the next map: Z-City writes its file, loads it, gives his things back
                C.SaveAllPlayers()
                C.LoadAllPlayers()
                expect(C.LoadedData[sid].AdvInvRecord).to.equal(key)
                b:KillSilent()
                b:Spawn()
                timer.Simple(0.3, function()
                    b:StripWeapons()
                    C.RestorePlayerData(b)
                    timer.Simple(0.5, function()
                        expect(I.IDClass[b:GetNW2Int("Helmet")]).to.equal(ZC().ByKey[oldHelmet()])
                        expect(wearsHelmet(b)).to.beTrue()
                        expect(slotOfGun(b)).to.exist()
                        -- not given twice: one gun, held by the slot
                        local guns = 0
                        for _, w in ipairs(b:GetWeapons()) do if w:GetClass() == GUN then guns = guns + 1 end end
                        expect(guns).to.equal(1)
                        local loose = 0
                        for _, e in ipairs(ents.FindByClass("ent_armor_" .. oldHelmet())) do loose = loose + 1 end
                        expect(loose).to.equal(0)
                        -- the mode changes: Z-City forgets its save, the inventory's record too
                        C.ClearSavedData()
                        expect(I.Record(key)).to.beNil()
                        strip(b)
                        done()
                    end)
                end)
            end,
        },
    },
}
