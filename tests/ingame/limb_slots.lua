--[[
    The Arms and Legs gear slots (arm guards, leg guards: the Fallout 4 marine extension's pieces): their
    network IDs and names, the armour of each covering its own body parts only, a save and a load keeping
    them, and death (advinv_death_drop 3: on the body, taken back from it; below 3: kept by the player).
    Run: supermarket/tools devkit/gmodtest.py test limb_slots
--]]
local I = AdvInv
local ARMS, LEGS, CHEST = "advinv_milou_fo4mca_m_arms", "advinv_milou_fo4mca_m_legs", "advinv_milou_fo4mca_m_chest"
local CIT = "models/player/group01/male_07.mdl"
local KEY = "advinv_test_limbs"

local function have()
    local C = I.ClassID or {}
    return C[ARMS] ~= nil and C[LEGS] ~= nil and C[CHEST] ~= nil
end

local function testBot(name)
    for _, p in ipairs(player.GetBots()) do
        if p:Nick() == name then
            if not p:Alive() then p:Spawn() end
            return p
        end
    end
    return player.CreateNextBot(name)
end

local function fresh()
    local p = testBot("ais_bot1")
    if not p:Alive() then p:Spawn() end
    I.SetDefaults(p)
    p:SetModel(CIT)
    return p
end

local function wear(p, cls)
    local t = scripted_ents.Get(cls)
    return I.Equip(p, { id = I.ClassID[cls], a = t and t.Armor or 0 }, {})
end

-- AIS's own armour hook (not the gamemode's hitgroup scaling): the damage a 50 hit leaves
local function hit(p, group)
    local spd = hook.GetTable().ScalePlayerDamage.AdvInv_Gear_SPD
    local d = DamageInfo()
    d:SetDamage(50)
    d:SetDamageType(DMG_BULLET)
    d:SetAttacker(game.GetWorld())
    p.AdvInvArmorWear = nil
    spd(p, group, d)
    p.AdvInvArmorWear = nil -- (not taken: no wear kept)
    return d:GetDamage()
end

local function bodyOf(p)
    for body in pairs(I.Bodies or {}) do
        if IsValid(body) and body.AdvInvOwner == p then return body end
    end
    for body in pairs(I.Bodies or {}) do if IsValid(body) then return body end end
end

local function clearBodies()
    for body in pairs(I.Bodies or {}) do if IsValid(body) then body:Remove() end end
end

return {
    groupName = "AIS Arms and Legs slots",
    cases = {
        {
            name = "Arms and Legs are gear slots, sent on the category's 4 bits, named in every language",
            func = function()
                for _, cat in ipairs({ "Arms", "Legs" }) do
                    expect(I.GearCat[cat]).to.beTrue()
                    local id = I.CategoryID[cat]
                    expect(id).to.exist()
                    expect(id).to.beBetween(0, 15)
                    expect(I.IDCategory[id]).to.equal(cat)
                    expect(I.SlotLabels[cat]).to.exist()
                    expect(I.SlotLabels[cat]).toNot.equal("slot_" .. cat)
                end
                local seen = {}
                for cat, id in pairs(I.CategoryID) do
                    expect(seen[id]).to.beNil() -- (no two slots share an ID)
                    seen[id] = cat
                end
                expect(I.ArmorZones.Arms).to.deepEqual({ HITGROUP_LEFTARM, HITGROUP_RIGHTARM })
                expect(I.ArmorZones.Legs).to.deepEqual({ HITGROUP_LEFTLEG, HITGROUP_RIGHTLEG })
            end,
        },
        {
            name = "The marine pieces go in their own slots: chest in Vest, arm guards in Arms, leg guards in Legs",
            when = have,
            func = function()
                local p = fresh()
                expect(wear(p, CHEST)).to.equal(true)
                expect(wear(p, ARMS)).to.equal(true)
                expect(wear(p, LEGS)).to.equal(true)
                expect(p:GetNW2Int("Vest")).to.equal(I.ClassID[CHEST])
                expect(p:GetNW2Int("Arms")).to.equal(I.ClassID[ARMS])
                expect(p:GetNW2Int("Legs")).to.equal(I.ClassID[LEGS])
                -- taken off: back to an item, the slot empty, the others untouched
                local it = I.TakeOff(p, "Arms")
                expect(it.id).to.equal(I.ClassID[ARMS])
                expect(p:GetNW2Int("Arms")).to.equal(1)
                expect(p:GetNW2Int("Vest")).to.equal(I.ClassID[CHEST])
                expect(p:GetNW2Int("Legs")).to.equal(I.ClassID[LEGS])
                I.SetDefaults(p)
            end,
        },
        {
            name = "Arm guards armour the arms only, leg guards the legs only",
            when = have,
            func = function()
                local p = fresh()
                local bare = { arm = hit(p, HITGROUP_LEFTARM), leg = hit(p, HITGROUP_RIGHTLEG), chest = hit(p, HITGROUP_CHEST) }
                wear(p, ARMS)
                expect(hit(p, HITGROUP_LEFTARM)).to.beLessThan(bare.arm)
                expect(hit(p, HITGROUP_RIGHTARM)).to.beLessThan(bare.arm)
                expect(hit(p, HITGROUP_LEFTLEG)).to.equal(bare.leg)
                expect(hit(p, HITGROUP_CHEST)).to.equal(bare.chest)
                wear(p, LEGS)
                expect(hit(p, HITGROUP_LEFTLEG)).to.beLessThan(bare.leg)
                expect(hit(p, HITGROUP_RIGHTLEG)).to.beLessThan(bare.leg)
                expect(hit(p, HITGROUP_CHEST)).to.equal(bare.chest)
                -- 80 of armour against a 50 hit: 30 left, 1 - 30/80 of it goes through
                expect(hit(p, HITGROUP_LEFTLEG)).to.aboutEqual(50 * (1 - 30 / 80))
                I.SetDefaults(p)
            end,
        },
        {
            name = "A save and a load keep the arm and leg guards (and their worn armour)",
            when = have,
            func = function()
                local p = fresh()
                wear(p, ARMS)
                wear(p, LEGS)
                p:SetNWInt("ArmsArmor", 55)
                I.Save(p, KEY)
                local rec = I.Record(KEY)
                expect(rec.s.Arms[1]).to.equal(ARMS)
                expect(rec.s.Legs[1]).to.equal(LEGS)
                I.SetDefaults(p)
                expect(p:GetNW2Int("Arms")).to.equal(1)
                I.Load(p, KEY)
                expect(p:GetNW2Int("Arms")).to.equal(I.ClassID[ARMS])
                expect(p:GetNW2Int("Legs")).to.equal(I.ClassID[LEGS])
                expect(p:GetNWInt("ArmsArmor")).to.equal(55)
                -- nothing went to the pockets instead
                for _, it in ipairs(I.Get(p, "Uniform")) do expect(it.id).toNot.equal(I.ClassID[ARMS]) end
                I.DeleteRecord(KEY)
                I.SetDefaults(p)
            end,
        },
        {
            name = "Death, advinv_death_drop 3: the arm and leg guards go on the body, once, and come back from it",
            when = have,
            async = true,
            timeout = 10,
            func = function()
                local old = GetConVar("advinv_death_drop"):GetInt()
                RunConsoleCommand("advinv_death_drop", "3")
                clearBodies()
                local p = fresh()
                timer.Simple(0.2, function()
                    wear(p, ARMS)
                    wear(p, LEGS)
                    p:Kill()
                    timer.Simple(0.5, function()
                        local body = bodyOf(p)
                        expect(IsValid(body)).to.beTrue()
                        expect(p:GetNW2Int("Arms")).to.equal(1)
                        expect(p:GetNW2Int("Legs")).to.equal(1)
                        expect(body.AdvInvSlots.Arms.id).to.equal(I.ClassID[ARMS])
                        expect(body.AdvInvSlots.Legs.id).to.equal(I.ClassID[LEGS])
                        expect(body:GetNW2Int("Arms")).to.equal(I.ClassID[ARMS])
                        -- nothing twice: not also in the body's pockets
                        local n = 0
                        for _, cont in ipairs(I.PLAYER_CONTAINERS) do
                            for _, it in ipairs(I.Get(body, cont)) do
                                if it.id == I.ClassID[ARMS] or it.id == I.ClassID[LEGS] then n = n + 1 end
                            end
                        end
                        expect(n).to.equal(0)
                        -- emptied the way a looter takes a slot (I.BodyClear): the slot reads empty again
                        I.BodyClear(body, "Arms")
                        expect(body:GetNW2Int("Arms")).to.equal(1)
                        expect(body.AdvInvSlots.Arms).to.beNil()
                        RunConsoleCommand("advinv_death_drop", tostring(old))
                        clearBodies()
                        p:Spawn()
                        done()
                    end)
                end)
            end,
        },
        {
            name = "Death, advinv_death_drop 1: the player keeps his arm and leg guards",
            when = have,
            async = true,
            timeout = 10,
            func = function()
                local old = GetConVar("advinv_death_drop"):GetInt()
                RunConsoleCommand("advinv_death_drop", "1")
                clearBodies()
                local p = fresh()
                timer.Simple(0.2, function()
                    wear(p, ARMS)
                    wear(p, LEGS)
                    p:Kill()
                    timer.Simple(0.5, function()
                        expect(p:GetNW2Int("Arms")).to.equal(I.ClassID[ARMS])
                        expect(p:GetNW2Int("Legs")).to.equal(I.ClassID[LEGS])
                        local body = bodyOf(p)
                        if IsValid(body) then
                            expect((body.AdvInvSlots or {}).Arms).to.beNil()
                            expect((body.AdvInvSlots or {}).Legs).to.beNil()
                        end
                        RunConsoleCommand("advinv_death_drop", tostring(old))
                        clearBodies()
                        p:Spawn()
                        I.SetDefaults(p)
                        done()
                    end)
                end)
            end,
        },
    },
}
