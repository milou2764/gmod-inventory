--[[
    AIS x Z-City (Workshop 3657285193, its content 3657294321 for the models), in the real engine
    (GLuaTest, dedicated DarkRP test server: Z-City's systems load in every gamemode).
    Run: supermarket/tools devkit/gmodtest.py test zcity
    Skipped when Z-City isn't mounted on the server.
--]]
local I = AdvInv

-- (not in Z-City's own gamemode: its rounds kill, respawn and re-class the bots in the middle of a
-- test; tests/ingame/zcity_gamemode.lua covers that gamemode)
local function have() return istable(hg) and istable(hg.armor) and I.ZC ~= nil and I.ZC.Active() and not I.ZC.Gamemode() end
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
    for cat in pairs(I.GearCat) do
        if cat ~= "Uniform" and I.SlotID(p, cat) > 1 then I.TakeOff(p, cat) end
    end
end
local function oldItem(key, x) return { id = I.ClassID[ZC().ByKey[key]], r = 0, a = 0, x = x } end
local function eqItem(class, x) return { id = I.ClassID[ZC().EquipByClass[class]], r = 0, a = 0, x = x } end
local function catOf(it) return I.Info(it.id).cat end
local function wearsOld(e, key) return IsValid(e) and istable(e.armors) and e.armors[ZC().Placement[key]] == key end
local function wornEq(e, class) return IsValid(e) and ZC().WornBy(e, class) or nil end
-- entities of a class that are not being removed
local function live(class)
    local n = 0
    for _, e in ipairs(ents.FindByClass(class)) do if not e:IsMarkedForDeletion() then n = n + 1 end end
    return n
end
local function itemClassIn(holder, cat)
    if holder.AdvInvSlots then return holder.AdvInvSlots[cat] and I.IDClass[holder.AdvInvSlots[cat].id] end
    return I.IDClass[holder:GetNW2Int(cat)]
end
local function clearWorld()
    for _, e in ipairs(ents.GetAll()) do
        local c = e:GetClass()
        if string.StartWith(c, "ent_armor_") or (ZC().EquipByClass[c] and not IsValid(e.WearOwner)) then e:Remove() end
    end
    for body in pairs(I.Bodies or {}) do if IsValid(body) then body:Remove() end end
end
-- the pieces used where one of each is enough: an old helmet (head) and a newer vest (torso)
local function oldHelmet()
    for key, class in SortedPairs(ZC().ByKey) do
        if scripted_ents.GetStored(class).t.AdvInvCategory == "Helmet" and util.IsValidModel(scripted_ents.GetStored(class).t.Model) then return key end
    end
end
local function newVest()
    for class, item in SortedPairs(ZC().EquipByClass) do
        if scripted_ents.GetStored(item).t.AdvInvCategory == "Vest" then return class end
    end
end
-- weapons: Z-City's own guns, one in the hands, one in another slot
local RIFLE, PISTOL = "weapon_akm", "weapon_glock17"
local function haveGuns() return have() and weapons.GetStored(RIFLE) ~= nil and weapons.GetStored(PISTOL) ~= nil end
local function gun(class, r) return { id = I.GENERIC_WEAPON, c = class, r = r or 10, a = 0 } end
-- guns of a class lying in the world (no owner, not being removed) / held by p
local function lying(class)
    local n = 0
    for _, w in ipairs(ents.FindByClass(class)) do
        if not IsValid(w:GetOwner()) and not IsValid(w:GetParent()) and not w:IsMarkedForDeletion() then n = n + 1 end
    end
    return n
end
local function held(p, class)
    local n = 0
    for _, w in ipairs(p:GetWeapons()) do if w:GetClass() == class then n = n + 1 end end
    return n
end
local function stripGuns(p)
    for _, cat in ipairs(I.WeaponCat) do if I.SlotID(p, cat) > 1 then I.TakeOff(p, cat) end end
    p:StripWeapons()
end
local function clearGuns()
    for _, c in ipairs({ RIFLE, PISTOL }) do
        for _, w in ipairs(ents.FindByClass(c)) do if not IsValid(w:GetOwner()) then w:Remove() end end
    end
end
local function armedDeath(mode, check)
    return function()
        setfenv(check, getfenv(1))
        local oldMode = GetConVar("advinv_death_drop"):GetInt()
        local function restore() RunConsoleCommand("advinv_death_drop", tostring(oldMode)) end
        RunConsoleCommand("advinv_death_drop", tostring(mode))
        local b = testBot("ais_bot1")
        clearWorld()
        clearGuns()
        timer.Simple(0.3, function()
            if not b:Alive() then b:Spawn() end
            strip(b)
            stripGuns(b)
            I.Equip(b, gun(RIFLE, 25))
            I.Equip(b, gun(PISTOL, 12))
            b:SelectWeapon(RIFLE)
            timer.Simple(0.2, function()
                local active = b:GetActiveWeapon()
                local inHand = IsValid(active) and active:GetClass() or nil
                b:Kill()
                timer.Simple(0.5, function()
                    local ok, err = pcall(check, b, restore, inHand)
                    if not ok then restore() error(err) end
                end)
            end)
        end)
    end
end
--[[ A death in an inventory mode (3: everything on the body; 1: the gear stays his), the bot wearing
     an old helmet and a newer vest worn down a little. ]]
local function deathCase(mode, check)
    return function()
        setfenv(check, getfenv(1))
        local oldMode = GetConVar("advinv_death_drop"):GetInt()
        local function restore() RunConsoleCommand("advinv_death_drop", tostring(oldMode)) end
        RunConsoleCommand("advinv_death_drop", tostring(mode))
        local b = testBot("ais_bot1")
        clearWorld()
        timer.Simple(0.3, function()
            if not b:Alive() then b:Spawn() end
            strip(b)
            local key, class = oldHelmet(), newVest()
            I.Equip(b, oldItem(key))
            I.Equip(b, eqItem(class))
            b.armors_health = b.armors_health or {}
            b.armors_health[key] = 61
            wornEq(b, class).Durability = 44
            b:Kill()
            timer.Simple(0.5, function()
                local ok, err = pcall(check, b, key, class, restore)
                if not ok then restore() error(err) end
            end)
        end)
    end
end

return {
    groupName = "AIS x Z-City",
    cases = {
        {
            name = "Every droppable Z-City piece and every newer head/torso/eyes piece is an item",
            when = have,
            func = function()
                local want = 0
                for placement, pieces in pairs(hg.armor) do
                    for key, data in pairs(pieces) do
                        local plc = istable(data) and (isstring(data[1]) and data[1] or placement)
                        if istable(data) and not (data.inbuilt or data.nodrop or data.whitelistClasses)
                            and isstring(data[2]) and data[2] ~= "" and (plc == "torso" or plc == "head" or plc == "face" or plc == "ears") then
                            want = want + 1
                            expect(ZC().ByKey[key]).to.exist()
                            expect(I.ClassID[ZC().ByKey[key]]).to.exist()
                        end
                    end
                end
                expect(want).to.beGreaterThan(15)
                expect(table.Count(ZC().ByKey)).to.equal(want)
                local eq = 0
                for class in pairs(scripted_ents.GetList()) do
                    if class ~= "ent_zcity_armor_base" and scripted_ents.IsBasedOn(class, "ent_zcity_armor_base") then
                        eq = eq + 1
                        expect(I.ClassID[ZC().EquipByClass[class] or ""]).to.exist()
                    end
                end
                expect(eq).to.beGreaterThan(5)
            end,
        },
        {
            name = "Every old Z-City piece: worn by Z-City, its wear kept off and on, Z-City's drop and pickup, nothing twice",
            when = have,
            func = function()
                local b = testBot("ais_bot1")
                local failures = {}
                local function fail(key, why) failures[#failures + 1] = key .. ": " .. why end
                for key, class in SortedPairs(ZC().ByKey) do
                    strip(b)
                    b.armors = {}
                    b:SyncArmor()
                    local ent = "ent_armor_" .. key
                    for _, e in ipairs(ents.FindByClass(ent)) do e:Remove() end
                    local ok, why = I.Equip(b, oldItem(key))
                    local cat = catOf(oldItem(key))
                    -- (Z-City's own refusal, told by Z-City: a mode's restriction, its karma-gated piece)
                    local zcityRefuses = not hg.CanEquipArmorPiece(b, key) or hook.Run("CanEquipArmor", b, key) == false
                    if not ok and zcityRefuses then
                    elseif not ok then fail(key, "refused " .. tostring(why))
                    elseif not wearsOld(b, key) then fail(key, "Z-City doesn't wear it")
                    else
                        b.armors_health = b.armors_health or {}
                        b.armors_health[key] = 42
                        local it = I.TakeOff(b, cat)
                        if wearsOld(b, key) then fail(key, "still worn after the take-off") end
                        local x = it and util.JSONToTable(it.x or "") or {}
                        if x.h ~= 42 then fail(key, "wear not kept: " .. tostring(it and it.x)) end
                        b.armors_health[key] = nil
                        if not (it and I.Equip(b, it)) then fail(key, "put on again: refused")
                        elseif not (wearsOld(b, key) and b.armors_health[key] == 42) then fail(key, "put on again: wear " .. tostring(b.armors_health[key])) end
                        -- Z-City's own drop: its entity is the item now
                        b.DropCD = 0
                        local dropped = hg.DropArmor(b, key)
                        if not dropped then fail(key, "Z-City refused to drop it")
                        else
                            if I.SlotID(b, cat) > 1 then fail(key, "slot kept after Z-City's drop") end
                            if live(ent) ~= 1 then fail(key, "entities after the drop: " .. live(ent)) end
                            -- its entity used: back in the slot, the entity gone
                            local e = ents.FindByClass(ent)[1]
                            if IsValid(e) then e:Use(b) end
                            if itemClassIn(b, cat) ~= class then fail(key, "not adopted from its entity") end
                            if not wearsOld(b, key) then fail(key, "not worn after its entity's use") end
                            if live(ent) ~= 0 then fail(key, "entities after the pickup: " .. live(ent)) end
                        end
                    end
                    local g = I.SpawnItem(oldItem(key), b:GetPos() + Vector(0, 0, 200))
                    if IsValid(g) then g:Remove() else fail(key, "no ground item") end
                end
                strip(b)
                expect(table.concat(failures, " | ")).to.equal("")
            end,
        },
        {
            name = "Every newer Z-City piece: one entity worn, its wear kept off and on, Z-City's use and drop, nothing twice",
            when = have,
            func = function()
                local b = testBot("ais_bot1")
                local failures = {}
                local function fail(class, why) failures[#failures + 1] = class .. ": " .. why end
                for class, item in SortedPairs(ZC().EquipByClass) do
                    strip(b)
                    for _, e in ipairs(ents.FindByClass(class)) do e:Remove() end
                    local cat = catOf(eqItem(class))
                    local ok, why = I.Equip(b, eqItem(class))
                    local e = wornEq(b, class)
                    if not ok then fail(class, "refused " .. tostring(why))
                    elseif not e then fail(class, "not worn")
                    elseif live(class) ~= 1 then fail(class, "entities when worn: " .. live(class))
                    else
                        e.Durability = 37
                        local it = I.TakeOff(b, cat)
                        if wornEq(b, class) or live(class) ~= 0 then fail(class, "left after the take-off: " .. live(class)) end
                        local x = it and util.JSONToTable(it.x or "") or {}
                        if x.d ~= 37 then fail(class, "wear not kept: " .. tostring(it and it.x)) end
                        I.Equip(b, it)
                        local e2 = wornEq(b, class)
                        if not (e2 and e2.Durability == 37) then fail(class, "put on again: wear " .. tostring(e2 and e2.Durability)) end
                        -- Z-City's drop (its menu: Unwear): the entity is the item, the slot freed
                        if e2 then e2:Unwear(b) end
                        if I.SlotID(b, cat) > 1 then fail(class, "slot kept after Z-City's drop") end
                        if live(class) ~= 1 then fail(class, "entities after the drop: " .. live(class)) end
                        -- used again: adopted, still one entity
                        if IsValid(e2) then e2:Use(b) end
                        if itemClassIn(b, cat) ~= item then fail(class, "not adopted when used") end
                        if live(class) ~= 1 then fail(class, "entities after its use: " .. live(class)) end
                    end
                    strip(b)
                    -- a fresh entity of Z-City's (a crate, a loadout) used: adopted, one entity
                    for _, x in ipairs(ents.FindByClass(class)) do x:Remove() end
                    local fresh = ents.Create(class)
                    fresh:SetPos(b:GetPos() + Vector(40, 0, 20))
                    fresh:Spawn()
                    fresh:Use(b)
                    if itemClassIn(b, cat) ~= item then fail(class, "fresh entity not adopted") end
                    if live(class) ~= 1 then fail(class, "entities after a fresh one's use: " .. live(class)) end
                    strip(b)
                    if live(class) ~= 0 then fail(class, "entities after the last take-off: " .. live(class)) end
                end
                expect(table.concat(failures, " | ")).to.equal("")
            end,
        },
        {
            name = "Death, gear on the body: Z-City's ragdoll is the body, worn by it once, looted both ways",
            when = have,
            async = true,
            timeout = 6,
            func = deathCase(3, function(b, key, class, restore)
                local rag = b:GetNWEntity("RagdollDeath")
                expect(IsValid(rag)).to.beTrue()
                expect(I.IsBody(rag)).to.beTrue()
                expect(itemClassIn(rag, "Helmet")).to.equal(ZC().ByKey[key])
                expect(itemClassIn(rag, "Vest")).to.equal(ZC().EquipByClass[class])
                expect(util.JSONToTable(rag.AdvInvSlots.Vest.x or "").d).to.equal(44)
                expect(wearsOld(rag, key)).to.beTrue()
                expect(wornEq(rag, class)).to.exist()
                expect(wornEq(b, class)).to.beNil()
                expect(live(class)).to.equal(1)
                -- looted: the vest with the inventory's window, the helmet with Z-City's menu
                local looter = testBot("ais_bot2")
                strip(looter)
                expect(I.Equip(looter, rag.AdvInvSlots.Vest)).to.beTrue()
                I.BodyClear(rag, "Vest")
                local plc = ZC().Placement[key]
                expect(hg.AddArmor(looter, key)).to.beTrue() -- (Z-City's TakeItem.Armor, sv_inventory.lua)
                rag.armors[plc] = nil
                hook.Run("ItemTransfer", looter, rag, plc, key)
                expect(itemClassIn(looter, "Vest")).to.equal(ZC().EquipByClass[class])
                expect(itemClassIn(looter, "Helmet")).to.equal(ZC().ByKey[key])
                expect(rag.AdvInvSlots.Vest).to.beNil()
                expect(rag.AdvInvSlots.Helmet).to.beNil()
                expect(wornEq(rag, class)).to.beNil()
                expect(wornEq(looter, class).Durability).to.equal(44)
                expect(live(class)).to.equal(1)
                expect(wearsOld(looter, key)).to.beTrue()
                expect(looter.armors_health and looter.armors_health[key]).to.equal(61)
                strip(looter)
                restore()
                timer.Simple(0.2, function() clearWorld() done() end)
            end),
        },
        {
            name = "Death, gear kept: nothing on Z-City's ragdoll, worn again once at the spawn",
            when = have,
            async = true,
            timeout = 6,
            func = deathCase(1, function(b, key, class, restore)
                local rag = b:GetNWEntity("RagdollDeath")
                expect(itemClassIn(b, "Helmet")).to.equal(ZC().ByKey[key])
                expect(itemClassIn(b, "Vest")).to.equal(ZC().EquipByClass[class])
                if IsValid(rag) then
                    expect(wearsOld(rag, key)).to.beFalse()
                    expect(wornEq(rag, class)).to.beNil()
                end
                expect(live(class)).to.equal(0)
                restore()
                b:Spawn()
                timer.Simple(0.5, function()
                    expect(wearsOld(b, key)).to.beTrue()
                    expect(b.armors_health and b.armors_health[key]).to.equal(61)
                    expect(wornEq(b, class)).to.exist()
                    expect(wornEq(b, class).Durability).to.equal(44)
                    expect(live(class)).to.equal(1)
                    strip(b)
                    timer.Simple(0.2, function() clearWorld() done() end)
                end)
            end),
        },
        {
            name = "Knocked down and standing up: the same life, the gear still his and worn once",
            when = have,
            async = true,
            timeout = 6,
            func = function()
                local b = testBot("ais_bot1")
                strip(b)
                local key, class = oldHelmet(), newVest()
                I.Equip(b, oldItem(key))
                I.Equip(b, eqItem(class))
                hg.Fake(b)
                timer.Simple(0.5, function()
                    expect(IsValid(b.FakeRagdoll)).to.beTrue()
                    expect(itemClassIn(b, "Helmet")).to.equal(ZC().ByKey[key])
                    expect(itemClassIn(b, "Vest")).to.equal(ZC().EquipByClass[class])
                    hg.FakeUp(b, true, true)
                    timer.Simple(0.5, function()
                        expect(b:Alive()).to.beTrue()
                        expect(IsValid(b.FakeRagdoll)).to.beFalse()
                        expect(itemClassIn(b, "Helmet")).to.equal(ZC().ByKey[key])
                        expect(itemClassIn(b, "Vest")).to.equal(ZC().EquipByClass[class])
                        expect(wearsOld(b, key)).to.beTrue()
                        expect(wornEq(b, class)).to.exist()
                        expect(live(class)).to.equal(1)
                        strip(b)
                        timer.Simple(0.2, function() clearWorld() done() end)
                    end)
                end)
            end,
        },
        {
            name = "Silent death (a round's restart): the items stay, worn again once at the spawn",
            when = have,
            async = true,
            timeout = 6,
            func = function()
                local b = testBot("ais_bot1")
                strip(b)
                local key, class = oldHelmet(), newVest()
                I.Equip(b, oldItem(key))
                I.Equip(b, eqItem(class))
                wornEq(b, class).Durability = 51
                b:KillSilent()
                timer.Simple(0.3, function()
                    expect(itemClassIn(b, "Helmet")).to.equal(ZC().ByKey[key])
                    expect(itemClassIn(b, "Vest")).to.equal(ZC().EquipByClass[class])
                    expect(live(class)).to.equal(0)
                    b:Spawn()
                    timer.Simple(0.5, function()
                        expect(wearsOld(b, key)).to.beTrue()
                        expect(wornEq(b, class)).to.exist()
                        expect(wornEq(b, class).Durability).to.equal(51)
                        expect(live(class)).to.equal(1)
                        strip(b)
                        timer.Simple(0.2, function() clearWorld() done() end)
                    end)
                end)
            end,
        },
        {
            name = "A Z-City class resets the armour: the inventory's piece is put on again; a class piece in its place sends it to the containers",
            when = have,
            async = true,
            timeout = 6,
            func = function()
                local b = testBot("ais_bot1")
                strip(b)
                local key = oldHelmet()
                local plc = ZC().Placement[key]
                I.Equip(b, oldItem(key))
                b.armors = {} -- (as a class sets it, without Z-City's functions)
                b:SyncArmor()
                timer.Simple(1.5, function()
                    expect(wearsOld(b, key)).to.beTrue()
                    -- a class piece (never dropped) on the head now
                    local classKey
                    for k, data in pairs(hg.armor[plc] or {}) do if istable(data) and data.nodrop then classKey = k break end end
                    if not classKey then strip(b) done() return end
                    b.armors[plc] = classKey
                    b:SyncArmor()
                    timer.Simple(1.5, function()
                        expect(b.armors[plc]).to.equal(classKey)
                        expect(I.SlotID(b, "Helmet")).to.equal(1)
                        local kept = 0
                        for _, it in ipairs(I.Get(b, "Uniform")) do if I.IDClass[it.id] == ZC().ByKey[key] then kept = kept + 1 end end
                        for _, e in ipairs(ents.FindByClass(ZC().ByKey[key])) do kept = kept + 1 e:Remove() end
                        expect(kept).to.equal(1)
                        b.armors = {}
                        b:SyncArmor()
                        local pockets = I.Get(b, "Uniform")
                        for i = #pockets, 1, -1 do if I.IDClass[pockets[i].id] == ZC().ByKey[key] then table.remove(pockets, i) end end
                        done()
                    end)
                end)
            end,
        },
        {
            name = "Death with guns, gear on the body: the gun in the hands falls as the item, the other on the body, nothing twice",
            when = haveGuns,
            async = true,
            timeout = 6,
            func = armedDeath(3, function(b, restore, inHand)
                expect(inHand == RIFLE or inHand == PISTOL).to.beTrue()
                local other = inHand == RIFLE and PISTOL or RIFLE
                local body
                for x in pairs(I.Bodies or {}) do if IsValid(x) and x.AdvInvSlots then body = x end end
                local rag = b:GetNWEntity("RagdollDeath")
                body = IsValid(rag) and I.IsBody(rag) and rag or body
                expect(IsValid(body)).to.beTrue()
                -- the other gun: an item on the body, no entity of it anywhere
                local otherOn, heldOn
                for cat, it in pairs(body.AdvInvSlots) do
                    if it.c == other then otherOn = cat end
                    if it.c == inHand then heldOn = cat end
                end
                expect(otherOn).to.exist()
                expect(heldOn).to.beNil()
                expect(lying(other)).to.equal(0)
                expect(istable(body.inventory) and istable(body.inventory.Weapons) and body.inventory.Weapons[other]).toNot.exist()
                -- the gun in hand: lying once, as the item
                expect(lying(inHand)).to.equal(1)
                local fallen
                for _, w in ipairs(ents.FindByClass(inHand)) do if not IsValid(w:GetOwner()) then fallen = w end end
                expect(I.ItemFromEntity(fallen)).to.exist()
                -- both taken by a looter beside the body: one of each, held, nothing left
                local looter = testBot("ais_bot2")
                strip(looter)
                stripGuns(looter)
                looter:SetPos(fallen:GetPos() + Vector(0, 40, 10))
                expect(I.Equip(looter, body.AdvInvSlots[otherOn])).to.beTrue()
                I.BodyClear(body, otherOn)
                looter.AdvInvUseDelay = nil
                I.Use(looter, fallen)
                timer.Simple(0.3, function()
                    expect(I.SlotOfWeaponClass(looter, RIFLE)).to.exist()
                    expect(I.SlotOfWeaponClass(looter, PISTOL)).to.exist()
                    expect(held(looter, RIFLE)).to.equal(1)
                    expect(held(looter, PISTOL)).to.equal(1)
                    expect(lying(RIFLE)).to.equal(0)
                    expect(lying(PISTOL)).to.equal(0)
                    stripGuns(looter)
                    restore()
                    clearWorld()
                    done()
                end)
            end),
        },
        {
            name = "Death with guns, gear kept: the gun that fell is gone, both given back once at the spawn",
            when = haveGuns,
            async = true,
            timeout = 6,
            func = armedDeath(1, function(b, restore)
                expect(I.SlotOfWeaponClass(b, RIFLE)).to.exist()
                expect(I.SlotOfWeaponClass(b, PISTOL)).to.exist()
                expect(lying(RIFLE)).to.equal(0)
                expect(lying(PISTOL)).to.equal(0)
                restore()
                b:Spawn()
                timer.Simple(0.5, function()
                    expect(held(b, RIFLE)).to.equal(1)
                    expect(held(b, PISTOL)).to.equal(1)
                    expect(lying(RIFLE)).to.equal(0)
                    stripGuns(b)
                    clearWorld()
                    done()
                end)
            end),
        },
        {
            name = "Z-City's loot menu takes a gun of its own from a body: into the inventory, held once, gone from the body",
            when = haveGuns,
            async = true,
            timeout = 6,
            func = function()
                local b, looter = testBot("ais_bot1"), testBot("ais_bot2")
                clearGuns()
                strip(b) stripGuns(b) strip(looter) stripGuns(looter)
                local oldMode = GetConVar("advinv_death_drop"):GetInt()
                RunConsoleCommand("advinv_death_drop", "3")
                timer.Simple(0.3, function()
                    b:Kill()
                    timer.Simple(0.5, function()
                        RunConsoleCommand("advinv_death_drop", tostring(oldMode))
                        local rag = b:GetNWEntity("RagdollDeath")
                        expect(IsValid(rag)).to.beTrue()
                        -- a gun Z-City put in the body (given by code, not an inventory item)
                        rag.inventory = rag.inventory or {}
                        rag.inventory.Weapons = rag.inventory.Weapons or {}
                        rag.inventory.Weapons[RIFLE] = true
                        -- Z-City's TakeItem.Weapons (homigrad/sv_inventory.lua), as its menu runs it
                        local weapon = ents.Create(RIFLE)
                        weapon.IsSpawned = true
                        weapon.init = true
                        weapon:Spawn()
                        weapon:SetPos(rag:GetPos())
                        looter:SetPos(rag:GetPos() + Vector(0, 40, 10)) -- (its menu needs him beside the body)
                        rag.inventory.Weapons[RIFLE] = nil
                        weapon.IsSpawned = false
                        weapon.init = false
                        if hook.Run("PlayerCanPickupWeapon", looter, weapon) then looter:PickupWeapon(weapon) end
                        timer.Simple(0.3, function()
                            expect(I.SlotOfWeaponClass(looter, RIFLE)).to.exist()
                            expect(held(looter, RIFLE)).to.equal(1)
                            expect(lying(RIFLE)).to.equal(0)
                            stripGuns(looter)
                            clearWorld()
                            done()
                        end)
                    end)
                end)
            end,
        },
        {
            name = "Knocked out with the rifle in hand and a sling: standing up, it is back in its slot, held once",
            when = haveGuns,
            async = true,
            timeout = 8,
            func = function()
                local b = testBot("ais_bot1")
                strip(b) stripGuns(b) clearGuns()
                I.Equip(b, gun(RIFLE, 22))
                local inv = b:GetNetVar("Inventory", {})
                inv.Weapons = inv.Weapons or {}
                inv.Weapons.hg_sling = true
                b:SetNetVar("Inventory", inv)
                b.inventory = inv
                timer.Simple(1.2, function()
                    b:SelectWeapon(RIFLE)
                    timer.Simple(1.5, function()
                        expect(IsValid(b:GetActiveWeapon()) and b:GetActiveWeapon():GetClass()).to.equal(RIFLE)
                        hg.Fake(b)
                        hook.Run("PlayerDropWeapon", b) -- (as when he passes out)
                        timer.Simple(0.5, function()
                            expect(IsValid(b.FakeRagdoll) and b.FakeRagdoll.rope_attach).to.exist()
                            hg.FakeUp(b, true, true)
                            timer.Simple(0.5, function()
                                expect(I.SlotOfWeaponClass(b, RIFLE)).to.exist()
                                expect(held(b, RIFLE)).to.equal(1)
                                expect(lying(RIFLE)).to.equal(0)
                                -- (Z-City gives him his sling back, as when it takes the rifle back itself)
                                expect((b:GetNetVar("Inventory", {}).Weapons or {}).hg_sling).to.beTrue()
                                stripGuns(b)
                                done()
                            end)
                        end)
                    end)
                end)
            end,
        },
        {
            name = "Knocked out with the rifle in hand, no sling: it lies there as the item (as Z-City leaves it), taken back once",
            when = haveGuns,
            async = true,
            timeout = 8,
            func = function()
                local b = testBot("ais_bot1")
                strip(b) stripGuns(b) clearGuns()
                I.Equip(b, gun(RIFLE, 22))
                local inv = b:GetNetVar("Inventory", {})
                if inv.Weapons then inv.Weapons.hg_sling = nil end
                b:SetNetVar("Inventory", inv)
                b.inventory = inv
                timer.Simple(1.2, function()
                    b:SelectWeapon(RIFLE)
                    timer.Simple(1.5, function()
                        expect(IsValid(b:GetActiveWeapon()) and b:GetActiveWeapon():GetClass()).to.equal(RIFLE)
                        hg.Fake(b)
                        hook.Run("PlayerDropWeapon", b)
                        timer.Simple(0.5, function()
                            hg.FakeUp(b, true, true)
                            timer.Simple(0.5, function()
                                expect(I.SlotOfWeaponClass(b, RIFLE)).to.beNil()
                                expect(held(b, RIFLE)).to.equal(0)
                                expect(lying(RIFLE)).to.equal(1)
                                local w
                                for _, x in ipairs(ents.FindByClass(RIFLE)) do if not IsValid(x:GetOwner()) then w = x end end
                                expect(I.ItemFromEntity(w).r).to.equal(22)
                                b:SetPos(w:GetPos() + Vector(0, 30, 10))
                                b.AdvInvUseDelay = nil
                                I.Use(b, w)
                                timer.Simple(0.3, function()
                                    expect(I.SlotOfWeaponClass(b, RIFLE)).to.exist()
                                    expect(held(b, RIFLE)).to.equal(1)
                                    expect(lying(RIFLE)).to.equal(0)
                                    stripGuns(b)
                                    done()
                                end)
                            end)
                        end)
                    end)
                end)
            end,
        },
        {
            name = "Knocked out, looted with Z-City's menu: his helmet and vest go to the looter with their wear, once",
            when = have,
            async = true,
            timeout = 6,
            func = function()
                local b, looter = testBot("ais_bot1"), testBot("ais_bot2")
                strip(b) strip(looter)
                clearWorld()
                local key, class = oldHelmet(), newVest()
                I.Equip(b, oldItem(key))
                I.Equip(b, eqItem(class))
                b.armors_health = b.armors_health or {}
                b.armors_health[key] = 0.6
                wornEq(b, class).Durability = 33
                hg.Fake(b)
                timer.Simple(0.5, function()
                    expect(IsValid(b.FakeRagdoll)).to.beTrue()
                    looter:SetPos(b:GetPos() + Vector(0, 40, 10))
                    -- Z-City's TakeItem.Armor and TakeItem.Equipment on a knocked-out player (homigrad/sv_inventory.lua)
                    local plc = ZC().Placement[key]
                    expect(hg.AddArmor(looter, key)).to.beTrue()
                    b.armors[plc] = nil
                    hook.Run("ItemTransfer", looter, b, plc, key)
                    local e = wornEq(b, class)
                    e:Unwear(b)
                    e:Use(looter)
                    expect(itemClassIn(looter, "Helmet")).to.equal(ZC().ByKey[key])
                    expect(looter.armors_health[key]).to.equal(0.6)
                    expect(itemClassIn(looter, "Vest")).to.equal(ZC().EquipByClass[class])
                    expect(wornEq(looter, class).Durability).to.equal(33)
                    expect(I.SlotID(b, "Helmet")).to.equal(1)
                    expect(I.SlotID(b, "Vest")).to.equal(1)
                    expect(live(class)).to.equal(1)
                    hg.FakeUp(b, true, true)
                    timer.Simple(1.5, function() -- (after the armour check: nothing comes back to him)
                        expect(I.SlotID(b, "Helmet")).to.equal(1)
                        expect(wearsOld(b, key)).to.beFalse()
                        expect(wornEq(b, class)).to.beNil()
                        expect(live(class)).to.equal(1)
                        strip(looter)
                        timer.Simple(0.2, function() clearWorld() done() end)
                    end)
                end)
            end,
        },
        {
            name = "Death, gear on the body: the newer piece taken with Z-City's menu goes to the looter with its wear, once",
            when = have,
            async = true,
            timeout = 6,
            func = deathCase(3, function(b, key, class, restore)
                local rag = b:GetNWEntity("RagdollDeath")
                expect(itemClassIn(rag, "Vest")).to.equal(ZC().EquipByClass[class])
                local looter = testBot("ais_bot2")
                strip(looter)
                looter:SetPos(rag:GetPos() + Vector(0, 40, 10))
                local e = wornEq(rag, class)
                expect(e).to.exist()
                e:Unwear(rag) -- (Z-City's TakeItem.Equipment)
                e:Use(looter)
                expect(itemClassIn(looter, "Vest")).to.equal(ZC().EquipByClass[class])
                expect(wornEq(looter, class).Durability).to.equal(44)
                expect(rag.AdvInvSlots and rag.AdvInvSlots.Vest).to.beNil()
                expect(live(class)).to.equal(1)
                strip(looter)
                restore()
                timer.Simple(0.2, function() clearWorld() done() end)
            end),
        },
        {
            name = "The load slowdown goes through Z-City's own speed",
            when = have,
            func = function()
                local b = testBot("ais_bot1")
                stub(I, "SpeedFactor").returns(0.5)
                local mul = { 1 }
                hook.Run("HG_MovementCalc_2", mul, b)
                expect(mul[1]).to.equal(0.5)
            end,
        },
        {
            name = "Knocked out, his gun taken with Z-City's menu: it leaves his slot for the looter's, once",
            when = haveGuns,
            async = true,
            timeout = 8,
            func = function()
                local b, looter = testBot("ais_bot1"), testBot("ais_bot2")
                strip(b) stripGuns(b) strip(looter) stripGuns(looter) clearGuns()
                I.Equip(b, gun(RIFLE, 18))
                I.Equip(b, gun(PISTOL, 9))
                timer.Simple(1.2, function()
                    b:SelectWeapon(PISTOL)
                    timer.Simple(1.2, function()
                        hg.Fake(b)
                        timer.Simple(0.5, function()
                            looter:SetPos(b:GetPos() + Vector(0, 40, 10))
                            -- Z-City's TakeItem.Weapons on a knocked-out player (homigrad/sv_inventory.lua)
                            local class = RIFLE
                            local active = b:GetActiveWeapon()
                            if IsValid(active) and active:GetClass() == class then class = PISTOL end
                            local weapon = b:GetWeapon(class)
                            expect(IsValid(weapon)).to.beTrue()
                            local inv = b.inventory or {}
                            if inv.Weapons then inv.Weapons[class] = nil end
                            b:DropWeapon(weapon)
                            weapon.IsSpawned = false
                            weapon.init = false
                            if hook.Run("PlayerCanPickupWeapon", looter, weapon) then looter:PickupWeapon(weapon) end
                            timer.Simple(0.3, function()
                                expect(I.SlotOfWeaponClass(b, class)).to.beNil()
                                expect(I.SlotOfWeaponClass(looter, class)).to.exist()
                                expect(held(looter, class)).to.equal(1)
                                expect(held(b, class)).to.equal(0)
                                expect(lying(class)).to.equal(0)
                                hg.FakeUp(b, true, true)
                                timer.Simple(0.5, function()
                                    expect(held(b, class)).to.equal(0) -- (not given back to him)
                                    stripGuns(b) stripGuns(looter)
                                    done()
                                end)
                            end)
                        end)
                    end)
                end)
            end,
        },
        {
            name = "Z-City puts a piece on where the inventory has another: the old one into the containers or on the ground, once",
            when = have,
            async = true,
            timeout = 4,
            func = function()
                local b = testBot("ais_bot1")
                strip(b)
                clearWorld()
                b.armors = {} b:SyncArmor()
                local helmets = {}
                for key, class in SortedPairs(ZC().ByKey) do
                    local t = scripted_ents.GetStored(class).t
                    if t.AdvInvCategory == "Helmet" and util.IsValidModel(t.Model) then helmets[#helmets + 1] = key end
                end
                expect(#helmets >= 2).to.beTrue()
                local a, c = helmets[1], helmets[2]
                I.Equip(b, oldItem(a))
                b.DropCD = 0
                expect(hg.AddArmor(b, c)).to.beTrue() -- (a loadout, a crate)
                timer.Simple(0.3, function()
                    expect(itemClassIn(b, "Helmet")).to.equal(ZC().ByKey[c])
                    expect(wearsOld(b, c)).to.beTrue()
                    local copies = 0
                    for _, cont in ipairs(I.PLAYER_CONTAINERS) do
                        for _, it in ipairs(I.Get(b, cont)) do if I.IDClass[it.id] == ZC().ByKey[a] then copies = copies + 1 end end
                    end
                    copies = copies + #ents.FindByClass(ZC().ByKey[a]) + #ents.FindByClass("ent_armor_" .. a)
                    expect(copies).to.equal(1)
                    strip(b)
                    clearWorld()
                    for _, cont in ipairs(I.PLAYER_CONTAINERS) do
                        local l = I.Get(b, cont)
                        for k = #l, 1, -1 do if I.IDClass[l[k].id] == ZC().ByKey[a] then table.remove(l, k) end end
                    end
                    done()
                end)
            end,
        },
        {
            name = "The inventory emptied while alive (another character, a job's inventory): Z-City's pieces leave too, nothing left",
            when = have,
            func = function()
                local b = testBot("ais_bot1")
                strip(b)
                local key, class = oldHelmet(), newVest()
                I.Equip(b, oldItem(key))
                I.Equip(b, eqItem(class))
                expect(live(class)).to.equal(1)
                I.Clear(b)
                expect(I.SlotID(b, "Helmet")).to.equal(1)
                expect(I.SlotID(b, "Vest")).to.equal(1)
                expect(wearsOld(b, key)).to.beFalse()
                expect(wornEq(b, class)).to.beNil()
                expect(live(class)).to.equal(0)
            end,
        },
        {
            name = "Z-City's forced drop (its admin tools, a body destroyed) off a player and off a body: the slot freed, one entity",
            when = have,
            async = true,
            timeout = 6,
            func = deathCase(3, function(b, key, class, restore)
                local rag = b:GetNWEntity("RagdollDeath")
                expect(itemClassIn(rag, "Helmet")).to.equal(ZC().ByKey[key])
                local dropped = hg.DropArmorForce(rag, key)
                expect(IsValid(dropped)).to.beTrue()
                expect(rag.AdvInvSlots.Helmet).to.beNil()
                expect(#ents.FindByClass("ent_armor_" .. key)).to.equal(1)
                dropped:Remove()
                -- off a living player
                local p = testBot("ais_bot2")
                strip(p)
                I.Equip(p, oldItem(key))
                local d2 = hg.DropArmorForce(p, key)
                expect(IsValid(d2)).to.beTrue()
                expect(I.SlotID(p, "Helmet")).to.equal(1)
                expect(wearsOld(p, key)).to.beFalse()
                d2:Remove()
                restore()
                timer.Simple(0.2, function() clearWorld() done() end)
            end),
        },
        {
            name = "Pieces covering the same part are refused: a mask and night vision (face), a full helmet and newer night vision (eyes)",
            when = have,
            func = function()
                local b = testBot("ais_bot1")
                strip(b)
                b.armors = {} b:SyncArmor()
                if ZC().ByKey.mask1 and ZC().ByKey.nightvision1 then
                    expect(I.Equip(b, oldItem("mask1"))).to.beTrue()
                    expect(I.Equip(b, oldItem("nightvision1"))).to.beFalse()
                    expect(wearsOld(b, "mask1")).to.beTrue()
                    strip(b)
                end
                if ZC().EquipByClass.ent_new_armor_helmet2 and ZC().EquipByClass.ent_new_nvg_base then
                    expect(I.Equip(b, eqItem("ent_new_armor_helmet2"))).to.beTrue()
                    expect(I.Equip(b, eqItem("ent_new_nvg_base"))).to.beFalse()
                    expect(live("ent_new_nvg_base")).to.equal(0)
                    expect(live("ent_new_armor_helmet2")).to.equal(1)
                    strip(b)
                end
                expect(live("ent_new_armor_helmet2")).to.equal(0)
            end,
        },
        {
            name = "A Z-City gun's attachments and a medicine's charges stay with the item",
            when = haveGuns,
            async = true,
            timeout = 4,
            func = function()
                local b = testBot("ais_bot1")
                strip(b) stripGuns(b) clearGuns()
                I.Equip(b, gun(RIFLE, 20))
                I.Equip(b, gun("weapon_medkit_sh", 0))
                timer.Simple(0.3, function()
                    local w = b:GetWeapon(RIFLE)
                    expect(IsValid(w)).to.beTrue()
                    local att = { sight = "test_sight" }
                    w.attachments = att
                    if w.SetNetVar then w:SetNetVar("attachments", att) end
                    local m = b:GetWeapon("weapon_medkit_sh")
                    expect(IsValid(m)).to.beTrue()
                    local info = m:GetInfo()
                    expect(istable(info)).to.beTrue()
                    local key = next(info)
                    local changed
                    if isnumber(info[key]) then
                        info[key] = info[key] - 1
                        changed = info[key]
                        m:SetInfo(info)
                    end
                    local rc, mc = I.SlotOfWeaponClass(b, RIFLE), I.SlotOfWeaponClass(b, "weapon_medkit_sh")
                    local ri, mi = I.TakeOff(b, rc), I.TakeOff(b, mc)
                    expect(ri and ri.x).to.exist()
                    I.Equip(b, ri)
                    I.Equip(b, mi)
                    timer.Simple(0.3, function()
                        local w2 = b:GetWeapon(RIFLE)
                        local a2 = (w2.GetNetVar and w2:GetNetVar("attachments")) or w2.attachments
                        expect(istable(a2) and a2.sight).to.equal("test_sight")
                        if changed then expect(b:GetWeapon("weapon_medkit_sh"):GetInfo()[key]).to.equal(changed) end
                        stripGuns(b)
                        done()
                    end)
                end)
            end,
        },
        {
            name = "Munitions at a death (each advinv_death_drop): the boxes where the mode puts them, never also in Z-City's ragdoll",
            when = have,
            async = true,
            timeout = 10,
            func = function()
                local AMMO = "7.62x39 mm"
                local b = testBot("ais_bot1")
                local oldMode = GetConVar("advinv_death_drop"):GetInt()
                local function boxRounds(holder)
                    local n = 0
                    for _, cont in ipairs(I.PLAYER_CONTAINERS) do
                        for _, it in ipairs(I.Get(holder, cont)) do
                            local info = I.Info(it.id, it.c)
                            if info.isBox and isstring(info.ammo) and string.lower(info.ammo) == string.lower(AMMO) then n = n + (it.r or 0) end
                        end
                    end
                    return n
                end
                local function prepare(mode, f)
                    RunConsoleCommand("advinv_death_drop", tostring(mode))
                    timer.Simple(0.3, function()
                        if not b:Alive() then b:Spawn() end
                        strip(b) stripGuns(b)
                        for _, cont in ipairs(I.PLAYER_CONTAINERS) do local l = I.Get(b, cont) for k = #l, 1, -1 do l[k] = nil end end
                        b:RemoveAllAmmo()
                        I.GiveRounds(b, AMMO, 45)
                        I.SyncAmmo(b)
                        expect(boxRounds(b)).to.equal(45)
                        b:Kill()
                        timer.Simple(0.5, f)
                    end)
                end
                prepare(3, function()
                    local rag = b:GetNWEntity("RagdollDeath")
                    expect(IsValid(rag)).to.beTrue()
                    expect(boxRounds(rag)).to.equal(45)
                    local zAmmo = rag.inventory and rag.inventory.Ammo or {}
                    expect(zAmmo[game.GetAmmoID(AMMO)]).to.beNil()
                    -- 1: what he carried stays on the body (the gear stays his)
                    prepare(1, function()
                        local rag1 = b:GetNWEntity("RagdollDeath")
                        local z1 = IsValid(rag1) and rag1.inventory and rag1.inventory.Ammo or {}
                        expect(z1[game.GetAmmoID(AMMO)]).to.beNil()
                        expect(boxRounds(rag1)).to.equal(45)
                        expect(boxRounds(b)).to.equal(0)
                        -- 0: nothing stays on the body, his boxes come back with him
                        prepare(0, function()
                            local rag2 = b:GetNWEntity("RagdollDeath")
                            local z2 = IsValid(rag2) and rag2.inventory and rag2.inventory.Ammo or {}
                            expect(z2[game.GetAmmoID(AMMO)]).to.beNil()
                            expect(boxRounds(b)).to.equal(45)
                            RunConsoleCommand("advinv_death_drop", tostring(oldMode))
                            b:Spawn()
                            timer.Simple(0.5, function()
                                expect(boxRounds(b)).to.equal(45)
                                expect(b:GetAmmoCount(AMMO)).to.equal(45)
                                for _, cont in ipairs(I.PLAYER_CONTAINERS) do local l = I.Get(b, cont) for k = #l, 1, -1 do l[k] = nil end end
                                b:RemoveAllAmmo()
                                clearWorld()
                                done()
                            end)
                        end)
                    end)
                end)
            end,
        },
        {
            name = "HL2 grenades are Z-City's own grenade weapon there, not the inventory's grenade items",
            when = have,
            func = function()
                for class, ammo in pairs(I.Grenades or {}) do
                    expect(isstring(ammo) and string.lower(ammo) == "grenade").to.beFalse()
                end
            end,
        },
        {
            name = "Saved and loaded again (a disconnect, a restart): the pieces come back worn, as worn down as they were",
            when = have,
            async = true,
            timeout = 5,
            func = function()
                local b = testBot("ais_bot1")
                strip(b)
                local key, class = oldHelmet(), newVest()
                local owner = "advinv_test_zcity_save"
                I.Equip(b, oldItem(key))
                I.Equip(b, eqItem(class))
                timer.Simple(0.2, function() -- (after the tick the inventory notes a piece's state at)
                    b.armors_health = b.armors_health or {}
                    b.armors_health[key] = 0.7
                    wornEq(b, class).Durability = 29
                    I.Save(b, owner)
                    I.Clear(b)
                    expect(wornEq(b, class)).to.beNil()
                    b.armors_health[key] = nil
                    I.Load(b, owner)
                    timer.Simple(1.5, function() -- (the armour check puts on what isn't worn)
                        expect(itemClassIn(b, "Helmet")).to.equal(ZC().ByKey[key])
                        expect(itemClassIn(b, "Vest")).to.equal(ZC().EquipByClass[class])
                        expect(wearsOld(b, key)).to.beTrue()
                        expect(b.armors_health[key]).to.equal(0.7)
                        expect(wornEq(b, class)).to.exist()
                        expect(wornEq(b, class).Durability).to.equal(29)
                        expect(live(class)).to.equal(1)
                        I.DeleteRecord(owner)
                        strip(b)
                        done()
                    end)
                end)
            end,
        },
        {
            name = "Killed while knocked down: the knock-down ragdoll's body gets his gear and guns, worn by it once, nothing twice",
            when = haveGuns,
            async = true,
            timeout = 8,
            func = function()
                local b = testBot("ais_bot1")
                local oldMode = GetConVar("advinv_death_drop"):GetInt()
                RunConsoleCommand("advinv_death_drop", "3")
                strip(b) stripGuns(b) clearGuns() clearWorld()
                local key, class = oldHelmet(), newVest()
                timer.Simple(0.3, function()
                    I.Equip(b, oldItem(key))
                    I.Equip(b, eqItem(class))
                    I.Equip(b, gun(RIFLE, 15))
                    hg.Fake(b)
                    timer.Simple(0.5, function()
                        b:Kill()
                        timer.Simple(0.6, function()
                            RunConsoleCommand("advinv_death_drop", tostring(oldMode))
                            local rag = b:GetNWEntity("RagdollDeath")
                            expect(IsValid(rag)).to.beTrue()
                            expect(I.IsBody(rag)).to.beTrue()
                            expect(itemClassIn(rag, "Helmet")).to.equal(ZC().ByKey[key])
                            expect(itemClassIn(rag, "Vest")).to.equal(ZC().EquipByClass[class])
                            expect(wearsOld(rag, key)).to.beTrue()
                            expect(wornEq(rag, class)).to.exist()
                            expect(live(class)).to.equal(1)
                            -- the rifle: on the body or lying as the item, once
                            local onBody = 0
                            for _, it in pairs(rag.AdvInvSlots) do if it.c == RIFLE then onBody = onBody + 1 end end
                            expect(onBody + lying(RIFLE)).to.equal(1)
                            expect(held(b, RIFLE)).to.equal(0)
                            expect(I.SlotOfWeaponClass(b, RIFLE)).to.beNil()
                            timer.Simple(0.2, function() clearWorld() clearGuns() done() end)
                        end)
                    end)
                end)
            end,
        },
        {
            name = "Death in mode 2: guns on the body, gear kept and worn again once at the spawn",
            when = haveGuns,
            async = true,
            timeout = 8,
            func = function()
                local b = testBot("ais_bot1")
                local oldMode = GetConVar("advinv_death_drop"):GetInt()
                RunConsoleCommand("advinv_death_drop", "2")
                strip(b) stripGuns(b) clearGuns() clearWorld()
                local key, class = oldHelmet(), newVest()
                timer.Simple(0.3, function()
                    I.Equip(b, oldItem(key))
                    I.Equip(b, eqItem(class))
                    I.Equip(b, gun(PISTOL, 7))
                    b:SelectWeapon("weapon_hands_sh")
                    timer.Simple(1, function()
                        b:Kill()
                        timer.Simple(0.6, function()
                            RunConsoleCommand("advinv_death_drop", tostring(oldMode))
                            local rag = b:GetNWEntity("RagdollDeath")
                            local onBody = 0
                            for _, it in pairs(IsValid(rag) and rag.AdvInvSlots or {}) do if it.c == PISTOL then onBody = onBody + 1 end end
                            expect(onBody + lying(PISTOL)).to.equal(1)
                            expect(I.SlotOfWeaponClass(b, PISTOL)).to.beNil()
                            expect(itemClassIn(b, "Helmet")).to.equal(ZC().ByKey[key])
                            expect(itemClassIn(b, "Vest")).to.equal(ZC().EquipByClass[class])
                            expect(live(class)).to.equal(0)
                            b:Spawn()
                            timer.Simple(0.5, function()
                                expect(wearsOld(b, key)).to.beTrue()
                                expect(wornEq(b, class)).to.exist()
                                expect(live(class)).to.equal(1)
                                expect(held(b, PISTOL)).to.equal(0)
                                strip(b)
                                timer.Simple(0.2, function() clearWorld() clearGuns() done() end)
                            end)
                        end)
                    end)
                end)
            end,
        },
        {
            name = "Disconnected wearing gear (Z-City kills a player who leaves): the gear exists once, on his body or still his",
            when = have,
            async = true,
            timeout = 14,
            func = function()
                local key, class = oldHelmet(), newVest()
                local oldMode = GetConVar("advinv_death_drop"):GetInt()
                local function leave(mode, name, check)
                    RunConsoleCommand("advinv_death_drop", tostring(mode))
                    clearWorld()
                    timer.Simple(0.3, function()
                        local b = player.CreateNextBot(name)
                        timer.Simple(3.5, function() -- (CW 2.0 touches a new player 3 s after he joins, without checking he is still there)
                            I.Equip(b, oldItem(key))
                            I.Equip(b, eqItem(class))
                            b:Kick("AIS test: disconnect")
                            timer.Simple(1, check)
                        end)
                    end)
                end
                leave(3, "ais_bot_leave3", function()
                    local bodies = 0
                    for body in pairs(I.Bodies or {}) do
                        if IsValid(body) and itemClassIn(body, "Vest") == ZC().EquipByClass[class] then
                            bodies = bodies + 1
                            expect(wornEq(body, class)).to.exist()
                            expect(itemClassIn(body, "Helmet")).to.equal(ZC().ByKey[key])
                        end
                    end
                    expect(bodies).to.equal(1)
                    expect(live(class)).to.equal(1)
                    expect(#ents.FindByClass("ent_armor_" .. key)).to.equal(0)
                    leave(1, "ais_bot_leave1", function()
                        -- (kept: still in his inventory, nothing of it on his ragdoll or in the world)
                        expect(live(class)).to.equal(0)
                        expect(#ents.FindByClass("ent_armor_" .. key)).to.equal(0)
                        expect(#ents.FindByClass(ZC().EquipByClass[class])).to.equal(0)
                        RunConsoleCommand("advinv_death_drop", tostring(oldMode))
                        clearWorld()
                        done()
                    end)
                end)
            end,
        },
        {
            name = "A piece's material, skin and a mask's disguise stay with the item off and on",
            when = have,
            func = function()
                local b = testBot("ais_bot1")
                strip(b)
                b.armors = {} b:SyncArmor()
                local checked = 0
                for _, key in ipairs({ "helmet1", "mask1", "vest3" }) do
                    local d = ZC().ByKey[key] and hg.armor[ZC().Placement[key]][key]
                    if d and istable(d.material) and #d.material > 2 then
                        local mat = d.material[3]
                        local z = ZC().Placement[key] == "face" or nil
                        expect(I.Equip(b, oldItem(key, util.TableToJSON({ m = mat, z = z })))).to.beTrue()
                        expect(b:GetNWString("ArmorMaterials" .. key, "")).to.equal(mat)
                        if z then expect(b:GetNetVar("zableval_masku", false)).to.beTrue() end
                        local it = I.TakeOff(b, catOf(oldItem(key)))
                        local x = util.JSONToTable(it.x or "") or {}
                        expect(x.m).to.equal(mat)
                        if z then
                            expect(x.z).to.beTrue()
                            expect(b:GetNetVar("zableval_masku", false)).to.beFalse()
                        end
                        b:SetNWString("ArmorMaterials" .. key, "")
                        expect(I.Equip(b, it)).to.beTrue()
                        expect(b:GetNWString("ArmorMaterials" .. key, "")).to.equal(mat)
                        if z then expect(b:GetNetVar("zableval_masku", false)).to.beTrue() end
                        strip(b)
                        checked = checked + 1
                    end
                end
                local d2 = ZC().ByKey.helmet2 and hg.armor[ZC().Placement.helmet2].helmet2
                if d2 and d2.skins then
                    expect(I.Equip(b, oldItem("helmet2", util.TableToJSON({ s = 2 })))).to.beTrue()
                    expect(b:GetNWInt("ArmorSkinshelmet2", 0)).to.equal(2)
                    local it = I.TakeOff(b, "Helmet")
                    expect((util.JSONToTable(it.x or "") or {}).s).to.equal(2)
                    checked = checked + 1
                end
                expect(checked).to.beGreaterThan(2)
                strip(b)
            end,
        },
    },
}
