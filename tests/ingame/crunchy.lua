--[[
    AIS x Crunchy's Ultimate Item Pickups (Workshop 2690914262), in the real engine (GLuaTest,
    dedicated test server). Run: supermarket/tools devkit/gmodtest.py test crunchy
    Always (imitations, no Workshop code): AdvInv.GainsToBoxes (rounds handed out by another addon's
    entity become boxes, kept by the next sync, nothing taken from the boxes, room or the ground) and a
    consumable that runs its entity's own Use. With the addon mounted: all of its pocketable entities
    taken with Use and used from the inventory with the same effect as where they lay, every ammunition
    pile, case and crate (rounds into boxes), its loot crates and crafting.
--]]
local I = AdvInv

local function have() return I.CrunchyActive == true and scripted_ents.GetStored("eft_medkit") ~= nil end

-- imitations: a medkit refused at full health, a food that overheals up to 250 (as Crunchy's are)
scripted_ents.Register({
    Type = "anim", Base = "base_anim", PrintName = "Test medkit", Spawnable = false,
    Initialize = function(self)
        self:SetModel("models/items/healthkit.mdl")
        if SERVER then self:PhysicsInit(SOLID_VPHYSICS) end
    end,
    Use = function(self, a)
        if a:Health() < a:GetMaxHealth() then
            a:SetHealth(math.Clamp(a:Health() + 25, 0, a:GetMaxHealth()))
            self:Remove()
        end
    end,
}, "zz_test_medkit")
scripted_ents.Register({
    Type = "anim", Base = "base_anim", PrintName = "Test food", Spawnable = false,
    Initialize = function(self)
        self:SetModel("models/props_junk/garbage_metalcan001a.mdl")
        if SERVER then self:PhysicsInit(SOLID_VPHYSICS) end
    end,
    Use = function(self, a)
        a:SetHealth(math.Clamp(a:Health() + 10, 0, 250))
        self:Remove()
    end,
}, "zz_test_food")
scripted_ents.Register({
    Type = "anim", Base = "base_anim", PrintName = "Test powder", Spawnable = false,
    Initialize = function(self)
        self:SetModel("models/props_junk/garbage_metalcan001a.mdl")
        if SERVER then self:PhysicsInit(SOLID_VPHYSICS) end
    end,
    StartTouch = function() end, -- (reacts to touch, as Crunchy's ingredients)
}, "zz_test_powder")
local TEST_ITEMS = {
    zz_test_medkit = { name = "Test medkit", model = "models/items/healthkit.mdl", mass = 10 },
    zz_test_food = { name = "Test food", model = "models/props_junk/garbage_metalcan001a.mdl", mass = 4 },
}

local function testBot(name)
    for _, p in ipairs(player.GetBots()) do
        if p:Nick() == name then
            if not p:Alive() then p:Spawn() end
            return p
        end
    end
    return player.CreateNextBot(name)
end

local function reset(p)
    if not p:Alive() then p:Spawn() end
    I.Clear(p)
    p:StripWeapons()
    p:StripAmmo()
    for _, cont in ipairs(I.PLAYER_CONTAINERS) do I.Set(p, cont, {}) end
    p.AdvInvAmmoTypes = nil
    p.AdvInvUseDelay = 0
    p:SetHealth(100)
    p:SetArmor(0)
    I.SyncAmmo(p)
end

-- rounds in boxes of that ammunition in his containers
local function boxes(p, ammo)
    local n = 0
    for _, cont in ipairs(I.PLAYER_CONTAINERS) do
        for _, it in ipairs(I.Get(p, cont)) do
            local info = I.Info(it.id, it.c)
            if info.isBox and info.ammo and string.lower(info.ammo) == string.lower(ammo) then n = n + (it.r or 0) end
        end
    end
    return n
end

-- all rounds in boxes, by lowercase type
local function allBoxes(p)
    local t = {}
    for _, cont in ipairs(I.PLAYER_CONTAINERS) do
        for _, it in ipairs(I.Get(p, cont)) do
            local info = I.Info(it.id, it.c)
            if info.isBox and info.ammo then
                local k = string.lower(info.ammo)
                t[k] = (t[k] or 0) + (it.r or 0)
            end
        end
    end
    return t
end

-- a suitcase on his back (100 points): what a pile or a crate gives fits
local function pack(p)
    local id = AdvInv.ClassID.advinv_suitcase
    if id and I.SlotID(p, "Rucksack") <= 1 then I.Equip(p, { id = id, r = 0, a = 0 }) end
end

-- rounds of boxes lying within 200 units of him, by lowercase type (removed when `take`)
local function ground(p, take)
    local t = {}
    for _, e in ipairs(ents.FindInSphere(p:GetPos(), 200)) do
        local it = not e:IsMarkedForDeletion() and I.ItemFromEntity(e)
        local info = it and I.Info(it.id, it.c)
        if info and info.isBox and info.ammo then
            local k = string.lower(info.ammo)
            t[k] = (t[k] or 0) + (it.r or 0)
            if take then e:Remove() end
        end
    end
    return t
end

local function items(p, class)
    local n, found = 0, nil
    for _, cont in ipairs(I.PLAYER_CONTAINERS) do
        for _, it in ipairs(I.Get(p, cont)) do
            if it.id == I.GENERIC_ENTITY and it.c == class then n, found = n + 1, it end
        end
    end
    return n, found
end

local function removeItem(p, item)
    for _, cont in ipairs(I.PLAYER_CONTAINERS) do
        local list = I.Get(p, cont)
        for k, it in ipairs(list) do
            if it == item then table.remove(list, k) I.MarkDirty(p, cont) return true end
        end
    end
end

local function live(class)
    local n = 0
    for _, e in ipairs(ents.FindByClass(class)) do if not e:IsMarkedForDeletion() then n = n + 1 end end
    return n
end

local function front(p, class)
    local ent = ents.Create(class)
    if not IsValid(ent) then return end
    ent:SetPos(p:GetPos() + p:GetForward() * 35 + Vector(0, 0, 25))
    ent:Spawn()
    ent:Activate()
    return ent
end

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

-- f(x, nextOne) for each x in list, f calling nextOne() when done; then fin
local function each(list, f, fin)
    local i = 0
    local function nextOne()
        i = i + 1
        if list[i] == nil then return fin() end
        f(list[i], function() timer.Simple(0, nextOne) end)
    end
    nextOne()
end

-- Crunchy's entities of its category that are not items: ammunition piles (Use), cases (Touch),
-- crates and supply units
local function givers()
    local piles, touch, other = {}, {}, {}
    for class, t in pairs(scripted_ents.GetList()) do
        local e = istable(t) and t.t
        if istable(e) and e.Category == I.CRUNCHY_CATEGORY and not I.CrunchyItems[class] then
            if rawget(e, "AdvInvCrunchyTouch") then touch[#touch + 1] = class
            elseif rawget(e, "AdvInvCrunchyUse") and string.find(class, "ammo", 1, true)
                and not string.find(class, "crate", 1, true) and not string.find(class, "supply", 1, true)
                and class ~= "weapon_ammo_spawn" then piles[#piles + 1] = class
            else other[#other + 1] = class end
        end
    end
    table.sort(piles) table.sort(touch) table.sort(other)
    return piles, touch, other
end

local cases = {
    -------------------------------------------------------------- the inventory's side (always)
    {
        name = "rounds an entity hands out become boxes: kept by the next sync, a type never held too (control: without, they are erased)",
        async = true, timeout = 10,
        func = function()
            local p = testBot("ais_bot1")
            reset(p)
            steps({
                function() end,
                function()
                    I.GiveRounds(p, "Pistol", 30) I.SyncAmmo(p)
                    I.GainsToBoxes(p, function()
                        p:GiveAmmo(12, "Pistol", true)
                        p:GiveAmmo(8, "SMG1", true)
                    end)
                end,
                function()
                    expect(boxes(p, "Pistol")).to.equal(42)
                    expect(boxes(p, "SMG1")).to.equal(8)
                    I.SyncAmmo(p)
                    expect(p:GetAmmoCount("Pistol")).to.equal(42)
                    expect(p:GetAmmoCount("SMG1")).to.equal(8)
                    p:GiveAmmo(12, "Pistol", true) -- (control: the game's way, no wrapper)
                end,
            }, 0.2, function()
                I.SyncAmmo(p)
                expect(p:GetAmmoCount("Pistol")).to.equal(42)
                expect(boxes(p, "Pistol")).to.equal(42)
                reset(p)
                done()
            end)
        end,
    },
    {
        name = "a reserve set to a level: above the boxes they are filled to it, below nothing is taken; nested calls count once",
        async = true, timeout = 10,
        func = function()
            local p = testBot("ais_bot1")
            reset(p)
            steps({
                function() end,
                function()
                    I.GiveRounds(p, "SMG1", 30) I.SyncAmmo(p)
                    I.GainsToBoxes(p, function() p:SetAmmo(120, "SMG1") end)
                end,
                function()
                    expect(boxes(p, "SMG1")).to.equal(120)
                    I.GainsToBoxes(p, function() p:SetAmmo(50, "SMG1") end)
                end,
                function()
                    expect(boxes(p, "SMG1")).to.equal(120)
                    expect(p:GetAmmoCount("SMG1")).to.equal(120)
                    I.GainsToBoxes(p, function()
                        I.GainsToBoxes(p, function() p:GiveAmmo(10, "SMG1", true) end)
                    end)
                end,
            }, 0.2, function()
                I.SyncAmmo(p)
                expect(boxes(p, "SMG1")).to.equal(130)
                expect(p:GetAmmoCount("SMG1")).to.equal(130)
                reset(p)
                done()
            end)
        end,
    },
    {
        name = "pockets full: the rounds fall at his feet as a box, not also in the reserve",
        async = true, timeout = 10,
        func = function()
            local p = testBot("ais_bot1")
            reset(p)
            local kit = { id = I.GENERIC_ENTITY, c = "item_healthkit" }
            steps({
                function() end,
                function()
                    for _, cont in ipairs(I.PLAYER_CONTAINERS) do
                        if I.HasContainer(p, cont) then
                            for _ = 1, 200 do
                                if not I.CanFit(p, cont, kit.id, kit.c) then break end
                                table.insert(I.Get(p, cont), { id = kit.id, c = kit.c })
                            end
                        end
                    end
                    I.GainsToBoxes(p, function() p:GiveAmmo(20, "357", true) end)
                end,
            }, 0.3, function()
                I.SyncAmmo(p)
                expect(boxes(p, "357")).to.equal(0)
                expect(p:GetAmmoCount("357")).to.equal(0)
                local ground = 0
                for _, e in ipairs(ents.FindInSphere(p:GetPos(), 200)) do
                    local it = not e:IsMarkedForDeletion() and I.ItemFromEntity(e)
                    local info = it and I.Info(it.id, it.c)
                    if info and info.isBox and info.ammo and string.lower(info.ammo) == "357" then
                        ground = ground + (it.r or 0)
                        e:Remove()
                    end
                end
                expect(ground).to.equal(20)
                reset(p)
                done()
            end)
        end,
    },
    {
        name = "a consumable that runs its entity's own Use: its effect, used up; refused at full health (the item stays); no entity left",
        async = true, timeout = 10,
        func = function()
            local p = testBot("ais_bot1")
            reset(p)
            for c, d in pairs(TEST_ITEMS) do
                I.PickupWhitelist[c] = d
                I.Consumables[c] = { entity = true }
            end
            local med = { id = I.GENERIC_ENTITY, c = "zz_test_medkit" }
            local food = { id = I.GENERIC_ENTITY, c = "zz_test_food" }
            steps({
                function() end,
                function()
                    p:SetHealth(50)
                    local ok = I.UseItem(p, med)
                    expect(ok).to.beTrue()
                    expect(p:Health()).to.equal(75)
                    p:SetHealth(100)
                    local ok2, why = I.UseItem(p, med)
                    expect(ok2).to.beFalse()
                    expect(why).to.equal(I.L("use_not_needed"))
                    local ok3 = I.UseItem(p, food)
                    expect(ok3).to.beTrue()
                    expect(p:Health()).to.equal(110)
                end,
            }, 0.2, function()
                expect(live("zz_test_medkit")).to.equal(0)
                expect(live("zz_test_food")).to.equal(0)
                reset(p)
                done()
            end)
        end,
    },
    {
        name = "such an entity is taken with Use into the pockets, not used where it lies",
        async = true, timeout = 10,
        func = function()
            local p = testBot("ais_bot1")
            reset(p)
            for c, d in pairs(TEST_ITEMS) do
                I.PickupWhitelist[c] = d
                I.Consumables[c] = { entity = true }
            end
            local ent
            steps({
                function() end,
                function()
                    p:SetHealth(50)
                    ent = front(p, "zz_test_medkit")
                    expect(hook.Run("PlayerUse", p, ent)).to.equal(false)
                end,
            }, 0.2, function()
                expect(items(p, "zz_test_medkit")).to.equal(1)
                expect(p:Health()).to.equal(50)
                expect(live("zz_test_medkit")).to.equal(0)
                reset(p)
                done()
            end)
        end,
    },

    -------------------------------------------------------------- with the addon
    {
        name = "its 126 entities are items, 115 used from the inventory, named as the addon names them",
        when = have,
        func = function()
            local n, used = 0, 0
            for c, d in pairs(I.CrunchyItems) do
                expect(scripted_ents.GetStored(c)).to.exist()
                expect(I.PickupWhitelist[c]).to.exist()
                n = n + 1
                if d[3] then
                    used = used + 1
                    expect(I.Consumables[c] and I.Consumables[c].entity).to.beTrue()
                else
                    expect(I.Consumables[c]).to.beNil()
                end
                expect(I.Info(I.GENERIC_ENTITY, c).name).to.equal(scripted_ents.Get(c).PrintName)
            end
            expect(n).to.equal(126)
            expect(used).to.equal(115)
        end,
    },
    {
        name = "each of them taken with Use goes into the pockets (126)",
        when = have, async = true, timeout = 120,
        func = function()
            local p = testBot("ais_bot1")
            local list = table.GetKeys(I.CrunchyItems)
            table.sort(list)
            local bad = {}
            each(list, function(c, nextOne)
                reset(p)
                timer.Simple(0.05, function()
                    local ent = front(p, c)
                    if not IsValid(ent) then bad[#bad + 1] = c .. " (not made)" return nextOne() end
                    local hp = p:Health()
                    if hook.Run("PlayerUse", p, ent) ~= false then bad[#bad + 1] = c .. " (used where it lay)" end
                    timer.Simple(0.05, function()
                        if items(p, c) ~= 1 then bad[#bad + 1] = c .. " (" .. items(p, c) .. " in the pockets)" end
                        if IsValid(ent) and not ent:IsMarkedForDeletion() then bad[#bad + 1] = c .. " (still lying)" ent:Remove() end
                        if p:Health() ~= hp then bad[#bad + 1] = c .. " (health changed)" end
                        nextOne()
                    end)
                end)
            end, function()
                expect(table.concat(bad, ", ")).to.equal("")
                reset(p)
                done()
            end)
        end,
    },
    {
        name = "each one used from the inventory does what it does where it lies, refusals included (115, low and full)",
        when = have, async = true, timeout = 180,
        func = function()
            local p = testBot("ais_bot1")
            local list = {}
            for c, d in pairs(I.CrunchyItems) do if d[3] then list[#list + 1] = c end end
            table.sort(list)
            local bad = {}
            local function state(hp, ar) p:SetHealth(hp) p:SetArmor(ar) end
            each(list, function(c, nextOne)
                local runs = { { 20, 0 }, { 100, 100 } }
                each(runs, function(s, nextRun)
                    reset(p)
                    -- where it lies (Crunchy's own Use)
                    state(s[1], s[2])
                    local ent = front(p, c)
                    local okUse = pcall(ent.Use, ent, p, p, USE_ON, 1)
                    local wantHp, wantAr = p:Health(), p:Armor()
                    local wantUsed = not IsValid(ent) or ent:IsMarkedForDeletion()
                    if IsValid(ent) and not ent:IsMarkedForDeletion() then ent:Remove() end
                    -- from the pockets
                    state(s[1], s[2])
                    local item = { id = I.GENERIC_ENTITY, c = c }
                    table.insert(I.Get(p, "Uniform"), item)
                    local ok = I.UseItem(p, item)
                    if ok then removeItem(p, item) end
                    local tag = c .. "@" .. s[1] .. "/" .. s[2]
                    if not okUse then bad[#bad + 1] = tag .. " (its Use errors)" end
                    if (ok and true or false) ~= wantUsed then bad[#bad + 1] = tag .. " (used " .. tostring(ok) .. ", where it lies " .. tostring(wantUsed) .. ")" end
                    if p:Health() ~= wantHp or p:Armor() ~= wantAr then
                        bad[#bad + 1] = tag .. string.format(" (%d/%d, where it lies %d/%d)", p:Health(), p:Armor(), wantHp, wantAr)
                    end
                    if items(p, c) ~= (ok and 0 or 1) then bad[#bad + 1] = tag .. " (item count)" end
                    timer.Simple(0.05, function()
                        if live(c) ~= 0 then bad[#bad + 1] = tag .. " (entity left)" end
                        for _, e in ipairs(ents.FindByClass(c)) do e:Remove() end
                        nextRun()
                    end)
                end, nextOne)
            end, function()
                expect(table.concat(bad, ", ")).to.equal("")
                reset(p)
                done()
            end)
        end,
    },
    {
        name = "each ammunition pile used: its rounds become boxes, and a second one adds to them (kept by the next sync)",
        when = have, async = true, timeout = 120,
        func = function()
            local p = testBot("ais_bot1")
            local piles = givers()
            expect(#piles).to.beGreaterThan(60)
            local bad = {}
            each(piles, function(c, nextOne)
                reset(p)
                pack(p)
                timer.Simple(0.05, function()
                    local first = front(p, c)
                    if hook.Run("PlayerUse", p, first) == false then bad[#bad + 1] = c .. " (taken as an item)" end
                    first:Use(p, p, USE_ON, 1)
                    local got, lying = allBoxes(p), ground(p)
                    local ammo = next(got) or next(lying)
                    local n = ammo and ((got[ammo] or 0) + (lying[ammo] or 0)) or 0
                    if not ammo or n <= 0 or (next(got) and next(got, next(got))) then
                        bad[#bad + 1] = c .. " (boxes " .. util.TableToJSON(got) .. ", ground " .. util.TableToJSON(lying) .. ")"
                        ground(p, true)
                        return nextOne()
                    end
                    local second = front(p, c)
                    second:Use(p, p, USE_ON, 1)
                    local inside = allBoxes(p)[ammo] or 0
                    local after = inside + (ground(p)[ammo] or 0)
                    timer.Simple(0.1, function()
                        I.SyncAmmo(p)
                        if not (after > n) then bad[#bad + 1] = c .. " (second: " .. n .. " -> " .. after .. ")" end
                        if (allBoxes(p)[ammo] or 0) ~= inside then bad[#bad + 1] = c .. " (boxes changed at the sync)" end
                        if p:GetAmmoCount(ammo) ~= inside then bad[#bad + 1] = c .. " (reserve " .. p:GetAmmoCount(ammo) .. " ~= boxes " .. inside .. ")" end
                        if live(c) ~= 0 then bad[#bad + 1] = c .. " (pile left)" end
                        for _, e in ipairs(ents.FindByClass(c)) do e:Remove() end
                        ground(p, true)
                        nextOne()
                    end)
                end)
            end, function()
                expect(table.concat(bad, ", ")).to.equal("")
                reset(p)
                done()
            end)
        end,
    },
    {
        name = "its cases touched fill the munition of the weapon in hand as boxes",
        when = have, async = true, timeout = 30,
        func = function()
            local p = testBot("ais_bot1")
            local _, touch = givers()
            expect(#touch).to.beGreaterThan(0)
            local bad = {}
            each(touch, function(c, nextOne)
                reset(p)
                timer.Simple(0.05, function()
                    p:Give("weapon_smg1", true)
                    p:SelectWeapon("weapon_smg1")
                    local ent = front(p, c)
                    if ent.Touch then ent:Touch(p) end
                    if ent.StartTouch and live(c) > 0 then ent:StartTouch(p) end
                    timer.Simple(0.1, function()
                        I.SyncAmmo(p)
                        local n = boxes(p, "SMG1")
                        if n <= 0 then bad[#bad + 1] = c .. " (no SMG1 boxes)" end
                        if p:GetAmmoCount("SMG1") ~= n then bad[#bad + 1] = c .. " (reserve ~= boxes)" end
                        for _, e in ipairs(ents.FindByClass(c)) do e:Remove() end
                        ground(p, true)
                        nextOne()
                    end)
                end)
            end, function()
                expect(table.concat(bad, ", ")).to.equal("")
                reset(p)
                done()
            end)
        end,
    },
    {
        name = "its resupply crate tops the boxes up to six magazines and takes nothing from fuller ones",
        when = function() return have() and scripted_ents.GetStored("contagion_ammo_crate") ~= nil end,
        async = true, timeout = 15,
        func = function()
            local p = testBot("ais_bot1")
            reset(p)
            local crate
            steps({
                function() end,
                function()
                    ground(p, true)
                    pack(p)
                    p:Give("weapon_smg1", true)
                    p:SelectWeapon("weapon_smg1")
                    p:GetWeapon("weapon_smg1"):SetClip1(20)
                    crate = front(p, "contagion_ammo_crate")
                    crate.UseTimer = 0
                    crate:Use(p, p, USE_ON, 1)
                end,
                function()
                    I.SyncAmmo(p)
                    expect(boxes(p, "SMG1")).to.equal(45 * 6 - 20)
                    expect(p:GetAmmoCount("SMG1")).to.equal(45 * 6 - 20)
                    I.GiveRounds(p, "SMG1", 30) I.SyncAmmo(p)
                    crate.UseTimer = 0
                    crate:Use(p, p, USE_ON, 1)
                end,
            }, 0.2, function()
                I.SyncAmmo(p)
                expect(boxes(p, "SMG1")).to.equal(45 * 6 - 20 + 30)
                expect(p:GetAmmoCount("SMG1")).to.equal(45 * 6 - 20 + 30)
                local lying = ground(p, true)
                expect(lying.smg1).to.beNil()
                expect(lying.smg1_grenade).to.beNil()
                if IsValid(crate) then crate:Remove() end
                reset(p)
                done()
            end)
        end,
    },
    {
        name = "its resupply crate with room for one box gives that box, nothing on the ground, use after use",
        when = function() return have() and scripted_ents.GetStored("contagion_ammo_crate") ~= nil end,
        async = true, timeout = 15,
        func = function()
            local p = testBot("ais_bot1")
            reset(p)
            local crate
            local kit = { id = I.GENERIC_ENTITY, c = "item_healthkit" }
            steps({
                function() end,
                function()
                    for _ = 1, 200 do
                        if not I.CanFit(p, "Uniform", kit.id, kit.c) then break end
                        table.insert(I.Get(p, "Uniform"), { id = kit.id, c = kit.c })
                    end
                    table.remove(I.Get(p, "Uniform")) -- (room for one box of 45: mass 8 < 10)
                    ground(p, true)
                    p:Give("weapon_smg1", true)
                    p:SelectWeapon("weapon_smg1")
                    p:GetWeapon("weapon_smg1"):SetClip1(20)
                    crate = front(p, "contagion_ammo_crate")
                    crate.UseTimer = 0
                    crate:Use(p, p, USE_ON, 1)
                end,
                function()
                    I.SyncAmmo(p)
                    expect(boxes(p, "SMG1")).to.equal(45)
                    expect(p:GetAmmoCount("SMG1")).to.equal(45)
                    crate.UseTimer = 0
                    crate:Use(p, p, USE_ON, 1)
                end,
            }, 0.2, function()
                I.SyncAmmo(p)
                expect(boxes(p, "SMG1")).to.equal(45)
                expect(p:GetAmmoCount("SMG1")).to.equal(45)
                local lying = ground(p, true)
                expect(lying.smg1).to.beNil()
                expect(lying.smg1_grenade).to.beNil()
                if IsValid(crate) then crate:Remove() end
                reset(p)
                done()
            end)
        end,
    },
    {
        name = "its resupply crate with a frag in hand: the grenades that fit become items, none on the ground, use after use; more than it sets: none taken",
        when = function() return have() and scripted_ents.GetStored("contagion_ammo_crate") ~= nil end,
        async = true, timeout = 15,
        func = function()
            local p = testBot("ais_bot1")
            reset(p)
            local crate
            local kit = { id = I.GENERIC_ENTITY, c = "item_healthkit" }
            local res = {}
            local function frags()
                local n = 0
                for _, cont in ipairs(I.PLAYER_CONTAINERS) do
                    for _, it in ipairs(I.Get(p, cont)) do
                        if it.id == I.GENERIC_AMMO and isstring(it.c) and string.lower(it.c) == "grenade" then n = n + (it.r or 0) end
                    end
                end
                return n
            end
            local function hold()
                p:Give("weapon_frag", true)
                p:SelectWeapon("weapon_frag")
            end
            steps({
                function() end,
                function()
                    I.GiveRounds(p, "Grenade", 1)
                    for _ = 1, 200 do
                        if not I.CanFit(p, "Uniform", kit.id, kit.c) then break end
                        table.insert(I.Get(p, "Uniform"), { id = kit.id, c = kit.c })
                    end
                    table.remove(I.Get(p, "Uniform")) -- (room for one to three grenades: mass 6, a kit 10)
                    I.MarkDirty(p, "Uniform")
                    ground(p, true)
                    I.SyncAmmo(p)
                    hold()
                end,
                function()
                    res.before = frags()
                    res.fit = math.min(6 - res.before, math.floor(I.Free(p, "Uniform") / 6))
                    crate = front(p, "contagion_ammo_crate")
                    crate.UseTimer = 0
                    crate:Use(p, p, USE_ON, 1)
                end,
                function()
                    res.first = frags()
                    crate.UseTimer = 0
                    crate:Use(p, p, USE_ON, 1)
                end,
                function() end, -- (sv_grenades' 0.2 s reconciliation has run)
                function()
                    res.second = frags()
                    res.lying = ground(p, true).grenade
                    -- more than it sets (8, a suitcase on his back): none taken
                    for _, cont in ipairs(I.PLAYER_CONTAINERS) do I.Set(p, cont, {}) end
                    pack(p)
                    I.GiveRounds(p, "Grenade", 8)
                    I.SyncAmmo(p)
                    hold()
                end,
                function()
                    res.full = frags()
                    crate.UseTimer = 0
                    crate:Use(p, p, USE_ON, 1)
                end,
                function() end,
            }, 0.25, function()
                I.SyncAmmo(p)
                local after, lying2 = frags(), ground(p, true).grenade
                if IsValid(crate) then crate:Remove() end
                reset(p)
                expect(res.before).to.equal(1)
                expect(res.fit > 0).to.beTrue()
                expect(res.first).to.equal(res.before + res.fit)
                expect(res.second).to.equal(res.first)
                expect(res.lying).to.beNil()
                expect(res.full).to.equal(8)
                expect(after).to.equal(8)
                expect(lying2).to.beNil()
                done()
            end)
        end,
    },
    {
        name = "an ammo pile made before its class was wrapped (placed by the map, brought back by a persistence addon) is wrapped too",
        when = function() return have() and scripted_ents.GetStored("re2_pistol_ammo") ~= nil and I.CrunchyRegister ~= nil end,
        async = true, timeout = 10,
        func = function()
            local p = testBot("ais_bot1")
            reset(p)
            local pile
            local function allBoxes()
                local n = 0
                for _, cont in ipairs(I.PLAYER_CONTAINERS) do
                    for _, it in ipairs(I.Get(p, cont)) do
                        if I.Info(it.id, it.c).isBox then n = n + (it.r or 0) end
                    end
                end
                return n
            end
            steps({
                function() end,
                function()
                    pack(p)
                    pile = front(p, "re2_pistol_ammo")
                    local t = pile:GetTable()
                    local orig = scripted_ents.GetStored("re2_pistol_ammo").t.AdvInvCrunchyUse
                    expect(isfunction(orig)).to.beTrue()
                    t.Use, t.AdvInvCrunchyUse = orig, nil -- (its own functions, as made before)
                    I.CrunchyRegister()
                    expect(rawget(t, "AdvInvCrunchyUse")).to.equal(orig)
                    pile:Use(p, p, USE_ON, 1)
                    -- the class registered again (a Lua refresh of the addon): its plain function back, our
                    -- marks left: wrapped again, once
                    local st = scripted_ents.GetStored("re2_pistol_ammo").t
                    st.Use = orig
                    I.CrunchyRegister()
                    expect(st.Use ~= orig).to.beTrue()
                    expect(st.AdvInvCrunchyUse).to.equal(orig)
                    local again = st.Use
                    I.CrunchyRegister()
                    expect(st.Use).to.equal(again)
                end,
                function() end,
            }, 0.2, function()
                I.SyncAmmo(p)
                local n = allBoxes()
                if IsValid(pile) then pile:Remove() end
                reset(p)
                expect(n > 0).to.beTrue()
                done()
            end)
        end,
    },
    {
        name = "two gunpowders dropped from the pockets onto each other still combine (its own crafting)",
        when = function() return have() and scripted_ents.GetStored("re2_gunpowder_a") ~= nil end,
        async = true, timeout = 15,
        func = function()
            local p = testBot("ais_bot1")
            reset(p)
            local pos = p:GetPos() + p:GetForward() * 60 + Vector(0, 0, 10)
            local before = live("re2_pistol_ammo")
            steps({
                function() end,
                function()
                    I.SpawnItem({ id = I.GENERIC_ENTITY, c = "re2_gunpowder_a" }, pos)
                    I.SpawnItem({ id = I.GENERIC_ENTITY, c = "re2_gunpowder_a" }, pos + Vector(0, 0, 12))
                end,
            }, 2, function()
                expect(live("re2_pistol_ammo")).to.equal(before + 1)
                expect(live("re2_gunpowder_a")).to.equal(0)
                for _, e in ipairs(ents.FindByClass("re2_pistol_ammo")) do e:Remove() end
                for _, e in ipairs(ents.FindByClass("re2_gunpowder_a")) do e:Remove() end
                reset(p)
                done()
            end)
        end,
    },
    -------------------------------------------------------------- dropping, crafting, crates, death
    {
        name = "whitelisted entities on the ground: a stack when nothing of theirs can run on it (taken one at a time, none lost), one entity each when they react to touch or when Use uses them where they lie (advinv_pickup_entities 0)",
        async = true, timeout = 15,
        func = function()
            local p = testBot("ais_bot1")
            reset(p)
            for c, d in pairs(TEST_ITEMS) do
                I.PickupWhitelist[c] = d
                I.Consumables[c] = { entity = true }
            end
            I.PickupWhitelist.zz_test_powder = { name = "Test powder", model = "models/props_junk/garbage_metalcan001a.mdl", mass = 1 }
            local old = GetConVar("advinv_pickup_entities"):GetString()
            local pos = p:GetPos() + p:GetForward() * 40 + Vector(0, 0, 10)
            local med = { id = I.GENERIC_ENTITY, c = "zz_test_medkit" }
            local powder = { id = I.GENERIC_ENTITY, c = "zz_test_powder" }
            local function clear()
                for _, c in ipairs({ "zz_test_medkit", "zz_test_powder" }) do
                    for _, e in ipairs(ents.FindByClass(c)) do e:Remove() end
                end
            end
            steps({
                function() pack(p) end,
                function()
                    -- default: a stack of 4
                    I.DropStack(med, 3, pos)
                    I.DropStack(med, 1, pos)
                    I.DropStack(powder, 3, pos + Vector(0, 60, 0))
                end,
                function()
                    expect(live("zz_test_medkit")).to.equal(1)
                    expect(I.GroundCount(ents.FindByClass("zz_test_medkit")[1])).to.equal(4)
                    -- (reacts to touch: one entity each)
                    expect(live("zz_test_powder")).to.equal(3)
                    local e = ents.FindByClass("zz_test_medkit")[1]
                    e:SetPos(p:GetPos() + p:GetForward() * 30 + Vector(0, 0, 20))
                    p.AdvInvUseDelay = 0
                    expect(hook.Run("PlayerUse", p, e)).to.equal(false)
                end,
                function()
                    -- all four taken (room for them), none lost, none used
                    expect(items(p, "zz_test_medkit")).to.equal(4)
                    expect(live("zz_test_medkit")).to.equal(0)
                    clear()
                    reset(p)
                    RunConsoleCommand("advinv_pickup_entities", "0")
                end,
                function()
                    I.DropStack(med, 3, pos)
                end,
                function()
                    expect(live("zz_test_medkit")).to.equal(3)
                    p:SetHealth(50)
                    local e = ents.FindByClass("zz_test_medkit")[1]
                    expect(hook.Run("PlayerUse", p, e)).toNot.equal(false)
                    e:Use(p, p, USE_ON, 1)
                end,
            }, 0.2, function()
                RunConsoleCommand("advinv_pickup_entities", old)
                expect(p:Health()).to.equal(75)
                expect(live("zz_test_medkit")).to.equal(2)
                clear()
                I.PickupWhitelist.zz_test_powder = nil
                reset(p)
                done()
            end)
        end,
    },
    {
        name = "each of its 12 recipes still combines with its ingredients dropped from the inventory on one spot",
        when = have, async = true, timeout = 60,
        func = function()
            local p = testBot("ais_bot1")
            local recipes = {
                { "re2_chem_fluid", "re2_chem_fluid", "re2_first_aid_med" },
                { "re2_gunpowder_a", "re2_gunpowder_a", "re2_pistol_ammo" },
                { "re2_gunpowder_b", "re2_gunpowder_b", "re2_shotgun_ammo" },
                { "re2_gunpowder_c", "re2_gunpowder_c", "re2_magnum_ammo_alt" },
                { "re2_gunpowder_d", "re2_gunpowder_d", "re2_smg_ammo" },
                { "re2_gunpowder_e", "re2_gunpowder_e", "re2_rifle_ammo" },
                { "re2_gunpowder_f", "re2_gunpowder_f", "re2_sniper_ammo" },
                { "re2_gunpowder_g", "re2_gunpowder_g", "re2_grenade_rounds" },
                { "re2_gunpowder_x", "re2_gunpowder_x", "re2_ammo_pile" },
                { "re4_herb_green", "re4_herb_green", "re4_herb_green_mix" },
                { "re4_herb_red", "re4_herb_green", "re4_herb_green_red_mix" },
                { "re4_herb_blue", "re4_herb_green_red_mix", "re4_herb_triple_mix" },
            }
            local bad = {}
            each(recipes, function(r, nextOne)
                reset(p)
                local pos = p:GetPos() + p:GetForward() * 70 + Vector(0, 0, 10)
                local before = live(r[3])
                -- (as the inventory window drops them: the real drop of one, then of the other, on one spot)
                I.DropStack({ id = I.GENERIC_ENTITY, c = r[1] }, 1, pos)
                I.DropStack({ id = I.GENERIC_ENTITY, c = r[2] }, 1, pos)
                timer.Simple(1.5, function()
                    if live(r[3]) ~= before + 1 then bad[#bad + 1] = r[1] .. "+" .. r[2] .. " (" .. (live(r[3]) - before) .. " " .. r[3] .. ")" end
                    if live(r[1]) + live(r[2]) ~= 0 then bad[#bad + 1] = r[1] .. "+" .. r[2] .. " (ingredients left)" end
                    for _, c in ipairs(r) do for _, e in ipairs(ents.FindByClass(c)) do e:Remove() end end
                    nextOne()
                end)
            end, function()
                expect(table.concat(bad, ", ")).to.equal("")
                reset(p)
                done()
            end)
        end,
    },
    {
        name = "with advinv_pickup_entities 0 its items are used where they lie (its own Use) and its piles still fill boxes",
        when = have, async = true, timeout = 10,
        func = function()
            local p = testBot("ais_bot1")
            reset(p)
            local old = GetConVar("advinv_pickup_entities"):GetString()
            local med, pile
            steps({
                function() RunConsoleCommand("advinv_pickup_entities", "0") end,
                function()
                    pack(p)
                    p:SetHealth(40)
                    med = front(p, "eft_medkit")
                    expect(hook.Run("PlayerUse", p, med)).toNot.equal(false)
                    med:Use(p, p, USE_ON, 1)
                    pile = front(p, "contagion_ammo_pistol")
                    expect(hook.Run("PlayerUse", p, pile)).toNot.equal(false)
                    pile:Use(p, p, USE_ON, 1)
                end,
            }, 0.3, function()
                RunConsoleCommand("advinv_pickup_entities", old)
                I.SyncAmmo(p)
                expect(p:Health()).to.equal(75)
                expect(items(p, "eft_medkit")).to.equal(0)
                expect(live("eft_medkit")).to.equal(0)
                expect(boxes(p, "Pistol")).to.beGreaterThan(0)
                expect(p:GetAmmoCount("Pistol")).to.equal(boxes(p, "Pistol"))
                reset(p)
                done()
            end)
        end,
    },
    {
        name = "its loot crates broken and supply units opened: what comes out is items, piles or crates, and the items are taken with Use",
        when = have, async = true, timeout = 60,
        func = function()
            local p = testBot("ais_bot1")
            local _, _, other = givers()
            local list = {}
            for _, c in ipairs(other) do
                if (string.find(c, "supply", 1, true) or string.find(c, "crate", 1, true)) and c ~= "contagion_ammo_crate"
                    and not string.find(c, "_opened", 1, true) then list[#list + 1] = c end
            end
            expect(#list).to.beGreaterThan(3)
            local bad, made, taken = {}, 0, 0
            each(list, function(c, nextOne)
                reset(p)
                pack(p)
                local seen = {}
                for _, e in ipairs(ents.GetAll()) do seen[e] = true end
                local ent = front(p, c)
                ent:SetPos(p:GetPos() + p:GetForward() * 80 + Vector(0, 0, 20))
                timer.Simple(0.3, function() -- (set up first, as one lying there)
                    if not IsValid(ent) then return end
                    if ent.OnTakeDamage then
                        local dmg = DamageInfo()
                        dmg:SetDamage(10000) dmg:SetAttacker(p) dmg:SetInflictor(p) dmg:SetDamageType(DMG_CLUB)
                        ent:TakeDamageInfo(dmg)
                    else
                        ent:Use(p, p, USE_ON, 1)
                    end
                end)
                timer.Simple(2.3, function()
                    -- an opened supply unit: opened in turn (its contents come out of it)
                    for _, e in ipairs(ents.GetAll()) do
                        if not seen[e] and IsValid(e) and string.find(e:GetClass(), "_opened", 1, true) then
                            seen[e] = true
                            pcall(e.Use, e, p, p, USE_ON, 1)
                        end
                    end
                    timer.Simple(1.5, function()
                        for _, e in ipairs(ents.GetAll()) do
                            if not seen[e] and IsValid(e) and not e:IsMarkedForDeletion() then
                                local t = scripted_ents.GetStored(e:GetClass())
                                if t and t.t and t.t.Category == I.CRUNCHY_CATEGORY then
                                    made = made + 1
                                    if I.CrunchyItems[e:GetClass()] then
                                        e:SetPos(p:GetPos() + p:GetForward() * 30 + Vector(0, 0, 20))
                                        p.AdvInvUseDelay = 0
                                        local n0 = items(p, e:GetClass())
                                        hook.Run("PlayerUse", p, e)
                                        if items(p, e:GetClass()) == n0 + 1 then taken = taken + 1
                                        else bad[#bad + 1] = c .. ": " .. e:GetClass() .. " not taken" end
                                    elseif not (rawget(t.t, "AdvInvCrunchyUse") or rawget(t.t, "AdvInvCrunchyTouch")
                                        or string.find(e:GetClass(), "supply", 1, true) or string.find(e:GetClass(), "crate", 1, true)) then
                                        bad[#bad + 1] = c .. ": " .. e:GetClass() .. " (neither item nor pile)"
                                    end
                                    e:Remove()
                                end
                            end
                        end
                        if IsValid(ent) then ent:Remove() end
                        nextOne()
                    end)
                end)
            end, function()
                print("[crunchy] crates: " .. made .. " things out, " .. taken .. " taken as items")
                expect(table.concat(bad, ", ")).to.equal("")
                expect(made).to.beGreaterThan(0)
                expect(taken).to.beGreaterThan(0)
                reset(p)
                done()
            end)
        end,
    },
    {
        name = "its other resupply crate (weapon_ammo_spawn) tops the boxes up too, nothing on the ground",
        when = function() return have() and scripted_ents.GetStored("weapon_ammo_spawn") ~= nil end,
        async = true, timeout = 10,
        func = function()
            local p = testBot("ais_bot1")
            reset(p)
            local crate
            steps({
                function() end,
                function()
                    ground(p, true)
                    pack(p)
                    p:Give("weapon_smg1", true)
                    p:SelectWeapon("weapon_smg1")
                    p:GetWeapon("weapon_smg1"):SetClip1(20)
                    crate = front(p, "weapon_ammo_spawn")
                    crate.UseTimer = 0
                    crate:Use(p, p, USE_ON, 1)
                end,
            }, 0.3, function()
                I.SyncAmmo(p)
                expect(boxes(p, "SMG1")).to.equal(45 * 6 - 20)
                expect(p:GetAmmoCount("SMG1")).to.equal(45 * 6 - 20)
                expect(ground(p, true).smg1).to.beNil()
                if IsValid(crate) then crate:Remove() end
                reset(p)
                done()
            end)
        end,
    },
    {
        name = "pocketed items dropped and taken back are the same items (no copy), and at death they stay on the body (mode 3)",
        when = have, async = true, timeout = 15,
        func = function()
            local p = testBot("ais_bot1")
            reset(p)
            local old = GetConVar("advinv_death_drop"):GetString()
            local classes = { "eft_medkit", "re4_herb_green", "stalker_armor_exo", "re2_gunpowder_a" }
            local function total(c, body)
                local n = items(p, c) + live(c)
                if IsValid(body) then
                    for _, cont in ipairs(I.PLAYER_CONTAINERS) do
                        local ok, list = pcall(I.Get, body, cont)
                        for _, it in ipairs(ok and list or {}) do if it.c == c then n = n + 1 end end
                    end
                end
                return n
            end
            steps({
                function() RunConsoleCommand("advinv_death_drop", "3") end,
                function()
                    pack(p)
                    for _, c in ipairs(classes) do I.Store(p, { id = I.GENERIC_ENTITY, c = c }) end
                    for _, c in ipairs(classes) do expect(items(p, c)).to.equal(1) end
                    -- dropped (as the window does), then taken back with Use
                    for _, c in ipairs(classes) do
                        local n, it = items(p, c)
                        removeItem(p, it)
                        I.DropStack(it, 1, p:GetPos() + p:GetForward() * 30 + Vector(0, 0, 20))
                    end
                end,
                function()
                    for _, c in ipairs(classes) do
                        expect(items(p, c)).to.equal(0)
                        expect(live(c)).to.equal(1)
                        local e = ents.FindByClass(c)[1]
                        p.AdvInvUseDelay = 0
                        hook.Run("PlayerUse", p, e)
                    end
                end,
                function()
                    for _, c in ipairs(classes) do
                        expect(items(p, c)).to.equal(1)
                        expect(live(c)).to.equal(0)
                    end
                    p:Kill()
                end,
                function() end,
            }, 0.4, function()
                local body = p.AdvInvLastBody
                expect(IsValid(body)).to.beTrue()
                for _, c in ipairs(classes) do expect(total(c, body)).to.equal(1) end
                RunConsoleCommand("advinv_death_drop", old)
                for b in pairs(I.Bodies or {}) do if IsValid(b) then b:Remove() end end
                reset(p)
                done()
            end)
        end,
    },
}

return {
    groupName = "AIS x Crunchy's Ultimate Item Pickups",
    afterAll = function()
        for c in pairs(TEST_ITEMS) do
            I.PickupWhitelist[c] = nil
            I.Consumables[c] = nil
            for _, e in ipairs(ents.FindByClass(c)) do e:Remove() end
        end
        for _, p in ipairs(player.GetBots()) do
            if p:Nick() == "ais_bot1" then reset(p) end
        end
    end,
    cases = cases,
}
