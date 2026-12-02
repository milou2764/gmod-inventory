--[[
    Gear covering other slots (ENT.BlocksSlots): the Fallout 4 marine helmet, closed (its own mask,
    goggles and ear pieces), refuses a gas mask, night vision and a headset under it, and goes on over
    none of them; a save made with both (an older server) loads the helmet and puts the other in the
    pockets, nothing lost. Also the marine chest piece's thickness on the back (slung weapons rest on it).
    Run: supermarket/tools devkit/gmodtest.py test covered_slots
--]]
local I = AdvInv
local HELMET = "advinv_milou_fo4mca_m_helmet"
local CHEST = "advinv_milou_fo4mca_m_chest"
local UNDER = { Gasmask = { "advinv_milou_pmc_gasmask", "advinv_cp_mask" }, NVGs = { "advinv_milou_pmc_nvg" },
    Radio = { "advinv_milou_pmc_headset" } }
local CIT = "models/player/group01/male_07.mdl"
local KEY = "advinv_test_covered"

local function classFor(slot)
    for _, cls in ipairs(UNDER[slot]) do
        if (I.ClassID or {})[cls] then return cls end
    end
end

local function have() return (I.ClassID or {})[HELMET] ~= nil and classFor("Gasmask") ~= nil end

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

local function item(cls)
    local t = scripted_ents.Get(cls)
    return { id = I.ClassID[cls], a = t and t.Armor or 0 }
end

return {
    groupName = "AIS covered slots",
    cases = {
        {
            name = "The closed marine helmet refuses a gas mask, night vision and a headset under it",
            when = have,
            func = function()
                local p = fresh()
                expect(I.Equip(p, item(HELMET), {})).to.equal(true)
                for slot in pairs(UNDER) do
                    local cls = classFor(slot)
                    if cls then
                        local ok, why = I.Equip(p, item(cls), {})
                        expect(ok).to.equal(false)
                        expect(why).to.equal(I.L("msg_remove_first", I.SlotYour.Helmet))
                        expect(p:GetNW2Int(slot)).to.equal(1)
                        expect(I.SlotCoveredBy(p, slot)).to.equal("Helmet")
                    end
                end
                -- the helmet off: they go on
                I.TakeOff(p, "Helmet")
                expect(I.Equip(p, item(classFor("Gasmask")), {})).to.equal(true)
                expect(p:GetNW2Int("Gasmask")).to.equal(I.ClassID[classFor("Gasmask")])
                I.SetDefaults(p)
            end,
        },
        {
            name = "The closed helmet doesn't go on over a worn gas mask (or night vision, or a headset)",
            when = have,
            func = function()
                for slot in pairs(UNDER) do
                    local cls = classFor(slot)
                    if cls then
                        local p = fresh()
                        expect(I.Equip(p, item(cls), {})).to.equal(true)
                        local ok, why = I.Equip(p, item(HELMET), {})
                        expect(ok).to.equal(false)
                        expect(why).to.equal(I.L("msg_remove_first", I.SlotYour[slot]))
                        expect(p:GetNW2Int("Helmet")).to.equal(1)
                        expect(p:GetNW2Int(slot)).to.equal(I.ClassID[cls])
                        I.SetDefaults(p)
                    end
                end
            end,
        },
        {
            name = "A save with the helmet and a gas mask both worn loads the helmet, the mask in the pockets",
            when = have,
            func = function()
                local p = fresh()
                local mask = classFor("Gasmask")
                expect(I.Equip(p, item(HELMET), {})).to.equal(true)
                p:SetNW2Int("Gasmask", I.ClassID[mask]) -- (worn together before the rule: an older save)
                I.Save(p, KEY)
                local rec = I.Record(KEY)
                expect(rec.s.Helmet[1]).to.equal(HELMET)
                expect(rec.s.Gasmask[1]).to.equal(mask)
                I.SetDefaults(p)
                I.Load(p, KEY)
                expect(p:GetNW2Int("Helmet")).to.equal(I.ClassID[HELMET])
                expect(p:GetNW2Int("Gasmask")).to.equal(1)
                local n = 0
                for _, cont in ipairs(I.PLAYER_CONTAINERS) do
                    for _, it in ipairs(I.Get(p, cont)) do
                        if it.id == I.ClassID[mask] then n = n + 1 end
                    end
                end
                expect(n).to.equal(1)
                I.DeleteRecord(KEY)
                I.SetDefaults(p)
            end,
        },
        {
            name = "Use on a gas mask on the ground under the closed helmet: into the pockets, no message to take it off",
            when = have,
            func = function()
                local p = fresh()
                expect(I.Equip(p, item(HELMET), {})).to.equal(true)
                local mask = classFor("Gasmask")
                local ent = I.SpawnItem(item(mask), p:EyePos() + p:GetAimVector() * 20)
                expect(IsValid(ent)).to.beTrue()
                local said, start = 0, net.Start
                net.Start = function(name, ...)
                    if name == "advinv_msg" then said = said + 1 end
                    return start(name, ...)
                end
                p.AdvInvUseDelay = 0
                local ok, err = pcall(I.Use, p, ent)
                net.Start = start
                expect(ok).to.beTrue()
                expect(said).to.equal(0)
                expect(p:GetNW2Int("Gasmask")).to.equal(1)
                local n = 0
                for _, cont in ipairs(I.PLAYER_CONTAINERS) do
                    for _, it in ipairs(I.Get(p, cont)) do
                        if it.id == I.ClassID[mask] then n = n + 1 end
                    end
                end
                expect(n).to.equal(1)
                if IsValid(ent) then ent:Remove() end
                I.SetDefaults(p)
            end,
        },
        {
            name = "The closed helmet doesn't go on a playermodel with its own mask only, and comes off when one is taken",
            when = function() return have() and I.HasBuiltInGear ~= nil end,
            func = function()
                -- (a playermodel with a mask in its mesh and nothing else built in, as a server declares one:
                -- every base model with a built-in mask also has a built-in helmet, refused already)
                local MASKED = "models/player/group02/male_04.mdl"
                local old = I.GearBuiltIn[MASKED]
                I.GearBuiltIn[MASKED] = { Gasmask = true }
                local p = fresh()
                p:SetModel(MASKED)
                expect(I.HasBuiltInGear(p, "Gasmask")).to.beTrue()
                expect(I.HasBuiltInGear(p, "Helmet")).to.beFalse()
                local ok, why = I.Equip(p, item(HELMET), {})
                expect(ok).to.equal(false)
                expect(why).to.equal(I.L(I.GearBuiltInMessages.Gasmask))
                expect(p:GetNW2Int("Helmet")).to.equal(1)
                -- worn on a citizen, then that model taken (a job): the helmet comes off, kept once
                p:SetModel(CIT)
                expect(I.Equip(p, item(HELMET), {})).to.equal(true)
                p:SetModel(MASKED)
                I.GearBuiltInCheck(p)
                expect(p:GetNW2Int("Helmet")).to.equal(1)
                local n = 0
                for _, cont in ipairs(I.PLAYER_CONTAINERS) do
                    for _, it in ipairs(I.Get(p, cont)) do
                        if it.id == I.ClassID[HELMET] then n = n + 1 end
                    end
                end
                for _, e in ipairs(ents.FindByClass(HELMET)) do
                    if IsValid(e) and e:GetPos():Distance(p:GetPos()) < 200 then n = n + 1 e:Remove() end
                end
                expect(n).to.equal(1) -- (in the pockets, or at his feet without room: once)
                I.GearBuiltIn[MASKED] = old
                p:SetModel(CIT)
                I.SetDefaults(p)
            end,
        },
        {
            name = "Bent pieces: no bone correction on the pack's own playermodel, one elsewhere",
            when = have,
            func = function()
                expect(I.BoneFit(CHEST, "models/kuma96/marinecombatarmor_male/marinecombatarmor_male_pm.mdl")).to.beNil()
                expect(I.BoneFit(CHEST, CIT)).to.exist()
                expect(I.ArmorZones.Arms).to.exist()
                expect(I.ArmorZones.Legs).to.exist()
            end,
        },
        {
            name = "The marine chest piece stands off the back: slung weapons rest on it",
            when = have,
            func = function()
                local t = scripted_ents.Get(CHEST)
                expect(t.CarryBackThickness).to.beBetween(1.5, 5)
                expect(scripted_ents.Get("advinv_milou_fo4mca_m_arms").CarryBackThickness).to.beNil()
            end,
        },
    },
}
