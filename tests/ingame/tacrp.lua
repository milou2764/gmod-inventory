--[[
    AIS x TacRP (Tactical RP Weapons, Workshop 3734712166), in the real engine (GLuaTest, dedicated
    test server). Run: supermarket/tools devkit/gmodtest.py test tacrp
    Skipped when TacRP isn't mounted on the server. What sv_tacrp.lua / sh_tacrp.lua promise, done
    through TacRP's own functions (Attach, Detach, PrimeGrenade, its ammo entities, its death hook),
    with every round, grenade and weapon counted after each action (nothing lost, nothing made).
--]]
local I = AdvInv

-- (not with Z-City's code loaded: its WeaponEquip hook switches to every weapon given and calls its
-- Deploy a tick later, even once the weapon is gone: TacRP's Deploy errors then, inventory or not)
local function have()
    local base = weapons.GetStored("tacrp_base")
    return istable(TacRP) and base ~= nil and base.AdvInvTacRPPatched == true and not istable(hg)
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

-- an empty inventory, no weapon, no reserve
local function reset(p)
    if not p:Alive() then p:Spawn() end
    I.Clear(p)
    p:StripWeapons()
    p:StripAmmo()
    for _, cont in ipairs(I.PLAYER_CONTAINERS) do I.Set(p, cont, {}) end
    p.AdvInvAmmoTypes = nil
    I.SyncAmmo(p)
end

local function weaponItem(class, r, x) return { id = I.GENERIC_WEAPON, c = class, r = r or 0, x = x } end

-- rounds of that ammunition in his containers (boxes; grenades are boxes of their own ammunition)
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

-- weapon items of that class in his containers
local function stored(p, class)
    local list = {}
    for _, cont in ipairs(I.PLAYER_CONTAINERS) do
        for _, it in ipairs(I.Get(p, cont)) do
            if it.id == I.GENERIC_WEAPON and it.c == class then list[#list + 1] = it end
        end
    end
    return list
end

-- entities of that class still there (a removed one stays until the end of the tick)
local function live(class)
    local n = 0
    for _, e in ipairs(ents.FindByClass(class)) do if not e:IsMarkedForDeletion() then n = n + 1 end end
    return n
end

-- f once the weapon is ready to act (its draw or throw animation over), at most 4 s later
local function whenReady(w, f, tries)
    tries = tries or 40
    if tries <= 0 or (IsValid(w) and not w:StillWaiting(nil, true)) then return f() end
    timer.Simple(0.1, function() whenReady(w, f, tries - 1) end)
end

local function extra(x) return isstring(x) and util.JSONToTable(x) or nil end

local function inHand(p, class)
    local w = p:GetWeapon(class)
    if IsValid(w) then p:SetActiveWeapon(w) end
    return w
end

-- the first attachment slot of w taking that category
local function slotFor(w, category)
    for i, slot in pairs(w.Attachments) do
        local cats = istable(slot.Category) and slot.Category or { slot.Category }
        if table.HasValue(cats, category) then return i end
    end
end

local function sweepList()
    local list = {}
    for _, w in ipairs(weapons.GetList()) do
        local c = w.ClassName
        if c and w.Spawnable and weapons.IsBasedOn(c, "tacrp_base") and not I.WeaponBlacklist[c]
            and not I.Grenades[c] and not string.StartWith(c, "tacrp_nade_") then
            list[#list + 1] = c
        end
    end
    table.sort(list)
    return list
end

--[[
    A death in an inventory mode with TacRP's things: an M4 with an extended magazine (33 rounds) in
    hand, a P250 holstered (12), two flashbangs, one primed as he dies. check(p, slot, thrown, restore)
    runs half a second after the death (thrown(): grenades thrown since the prime).
--]]
-- GMod runs DoPlayerDeath hooks in no fixed order: first = "inventory" or "tacrp" puts the
-- inventory's two death hooks or TacRP's grenade drop first (one hook calling them in that order)
local ORDER_HOOKS = { "AdvInv_DeathBody", "AdvInv_Grenades", "TacRP_DropGrenade" }
local function forceOrder(first)
    local t = hook.GetTable().DoPlayerDeath
    local saved = {}
    for _, name in ipairs(ORDER_HOOKS) do saved[name] = t[name] hook.Remove("DoPlayerDeath", name) end
    local order = first == "tacrp" and { "TacRP_DropGrenade", "AdvInv_DeathBody", "AdvInv_Grenades" } or ORDER_HOOKS
    hook.Add("DoPlayerDeath", "AdvInvTest_Order", function(...)
        for _, name in ipairs(order) do if saved[name] then saved[name](...) end end
    end)
    return function()
        hook.Remove("DoPlayerDeath", "AdvInvTest_Order")
        for name, f in pairs(saved) do hook.Add("DoPlayerDeath", name, f) end
    end
end

local function armedDeath(mode, check, first)
    return function()
        setfenv(check, getfenv(1))
        local oldMode = GetConVar("advinv_death_drop"):GetInt()
        local count, nade = 0, TacRP.QuickNades.flashbang
        local unorder = first and forceOrder(first) or function() end
        local function restore()
            unorder()
            RunConsoleCommand("advinv_death_drop", tostring(oldMode))
            hook.Remove("OnEntityCreated", "AdvInvTest_TacRPDeath")
            for _, e in ipairs(ents.FindByClass(nade.GrenadeEnt)) do e:Remove() end
            for body in pairs(I.Bodies or {}) do if IsValid(body) then body:Remove() end end
            for _, e in ipairs(ents.FindByClass("tacrp_m4")) do if not IsValid(e:GetOwner()) then e:Remove() end end
        end
        RunConsoleCommand("advinv_death_drop", tostring(mode))
        local p = testBot("ais_bot1")
        reset(p)
        timer.Simple(0.3, function()
            local s = slotFor(weapons.Get("tacrp_m4"), "perk_extendedmag")
            I.Equip(p, weaponItem("tacrp_p250", 12))
            I.Equip(p, weaponItem("tacrp_m4", 33, util.TableToJSON({ a = { [s] = "acc_extmag_rifle" } })))
            I.GiveRounds(p, nade.Ammo, 2)
            I.SyncAmmo(p)
            p:SetNWInt("ti_nade", nade.Index)
            local w = inHand(p, "tacrp_m4")
            whenReady(w, function()
                hook.Add("OnEntityCreated", "AdvInvTest_TacRPDeath", function(e)
                    if e:GetClass() == nade.GrenadeEnt then count = count + 1 end
                end)
                w:PrimeGrenade()
                local primed = w:GetPrimedGrenade()
                p:Kill()
                timer.Simple(0.5, function()
                    local ok, err = pcall(function()
                        expect(primed).to.beTrue()
                        check(p, s, function() return count end, restore)
                    end)
                    if not ok then restore() error(err) end
                end)
            end)
        end)
    end
end

return {
    groupName = "AIS x TacRP",

    cases = {
        {
            name = "every TacRP weapon: its slot, its magazine, its state and no free rounds",
            when = have,
            func = function()
                local p = testBot("ais_bot1")
                local fails = {}
                local list = sweepList()
                for _, class in ipairs(list) do
                    reset(p)
                    local swep = weapons.Get(class)
                    local cap = tonumber(I.SwepClipSize(swep)) or -1
                    local want = cap > 1 and cap - 1 or 0 -- (a magazine not full: told apart from a fresh one)
                    local ok, why = I.Equip(p, weaponItem(class, want))
                    local w = p:GetWeapon(class)
                    if not ok or not IsValid(w) then
                        fails[#fails + 1] = class .. ": not equipped (" .. tostring(why) .. ")"
                    else
                        local ammo = w:GetPrimaryAmmoType() >= 0 and game.GetAmmoName(w:GetPrimaryAmmoType()) or nil
                        I.SyncAmmo(p)
                        if cap > 0 and w:Clip1() ~= want then fails[#fails + 1] = class .. ": magazine " .. w:Clip1() .. " not " .. want end
                        if ammo and p:GetAmmoCount(ammo) ~= 0 then fails[#fails + 1] = class .. ": " .. p:GetAmmoCount(ammo) .. " free " .. ammo end
                        local cat = I.Info(I.GENERIC_WEAPON, class).cat
                        local item = I.TakeOff(p, cat)
                        if not item or item.r ~= (cap > 0 and want or item.r) then
                            fails[#fails + 1] = class .. ": taken off with " .. tostring(item and item.r) .. " rounds"
                        elseif not istable(extra(item.x)) then
                            fails[#fails + 1] = class .. ": no state kept (" .. tostring(item.x) .. ")"
                        elseif IsValid(p:GetWeapon(class)) then
                            fails[#fails + 1] = class .. ": still held after taking it off"
                        else
                            -- and back: the same magazine, nothing handed back
                            I.Equip(p, item)
                            local w2 = p:GetWeapon(class)
                            I.SyncAmmo(p)
                            if not IsValid(w2) then fails[#fails + 1] = class .. ": not equipped again"
                            elseif cap > 0 and w2:Clip1() ~= want then fails[#fails + 1] = class .. ": magazine " .. w2:Clip1() .. " after the round trip"
                            elseif ammo and (p:GetAmmoCount(ammo) ~= 0 or boxes(p, ammo) ~= 0) then fails[#fails + 1] = class .. ": rounds made on the round trip" end
                        end
                    end
                end
                reset(p)
                expect(#list).to.beGreaterThan(50)
                expect(table.concat(fails, "; ")).to.equal("")
            end,
        },

        {
            name = "attachments, fire mode and a bigger magazine travel with the item, at once",
            when = have,
            func = function()
                local p = testBot("ais_bot1")
                reset(p)
                I.Equip(p, weaponItem("tacrp_m4", 0))
                local w = inHand(p, "tacrp_m4")
                local s = slotFor(w, "perk_extendedmag")
                expect(s).to.exist()
                w:Attach(s, "acc_extmag_rifle", true)
                expect(w.Attachments[s].Installed).to.equal("acc_extmag_rifle")
                local cap = w:GetCapacity()
                expect(cap).to.beGreaterThan(30)
                w:SetClip1(cap)
                if w:GetFiremodeAmount() >= 2 then w:SetFiremode(2) end
                local fm = w:GetFiremode()
                local item = I.TakeOff(p, "PrimaryWep")
                local d = extra(item.x)
                expect(d.a[s]).to.equal("acc_extmag_rifle") -- (JSON gives the key back as a number)
                expect(d.f).to.equal(fm)
                expect(item.r).to.equal(cap)
                -- equipped again: on in the same tick, the bigger magazine kept whole
                I.Equip(p, item)
                local w2 = p:GetWeapon("tacrp_m4")
                expect(w2.Attachments[s].Installed).to.equal("acc_extmag_rifle")
                expect(w2:Clip1()).to.equal(cap)
                expect(w2:GetFiremode()).to.equal(fm)
                I.SyncAmmo(p)
                expect(p:GetAmmoCount("smg1")).to.equal(0)
                expect(boxes(p, "smg1")).to.equal(0)
                reset(p)
            end,
        },

        {
            name = "stored, saved, on the ground and picked up by another: the same weapon",
            when = have,
            async = true,
            timeout = 10,
            func = function()
                local p, q = testBot("ais_bot1"), testBot("ais_bot2")
                reset(p) reset(q)
                I.Equip(p, weaponItem("tacrp_m4", 0))
                local w = inHand(p, "tacrp_m4")
                local s = slotFor(w, "perk_extendedmag")
                w:Attach(s, "acc_extmag_rifle", true)
                w:SetClip1(33)
                local item = I.TakeOff(p, "PrimaryWep")
                -- saved and read back
                local back = I.UnpackItems(I.PackItems({ item }))
                expect(back[1].x).to.equal(item.x)
                expect(back[1].r).to.equal(33)
                -- dropped where the other one stands, picked up by him with Use
                q:SetPos(p:GetPos() + Vector(60, 0, 0))
                local ent = I.SpawnItem(item, q:GetPos() + Vector(0, 0, 40) + q:GetForward() * 20)
                expect(IsValid(ent)).to.beTrue()
                timer.Simple(0.5, function()
                    I.Use(q, ent)
                    local got = stored(q, "tacrp_m4")
                    if #got == 0 and q:GetNWString("PrimaryWepClass", "") == "tacrp_m4" then
                        got = { I.TakeOff(q, "PrimaryWep") }
                    end
                    expect(#got).to.equal(1)
                    expect(IsValid(ent) and not ent:IsMarkedForDeletion()).to.beFalse()
                    local it = got[1]
                    for k, x in ipairs(stored(q, "tacrp_m4")) do if x == it then table.remove(I.Get(q, "Uniform"), k) end end
                    I.Equip(q, it)
                    local w2 = q:GetWeapon("tacrp_m4")
                    expect(w2.Attachments[s].Installed).to.equal("acc_extmag_rifle")
                    expect(w2:Clip1()).to.equal(33)
                    expect(live("tacrp_m4")).to.equal(1) -- (his, in hand: nothing left on the ground)
                    reset(p) reset(q)
                    done()
                end)
            end,
        },

        {
            name = "a smaller magazine (extended one taken off): the rounds over it become boxes",
            when = have,
            func = function()
                local p = testBot("ais_bot1")
                reset(p)
                I.Equip(p, weaponItem("tacrp_m4", 0))
                local w = inHand(p, "tacrp_m4")
                local s = slotFor(w, "perk_extendedmag")
                w:Attach(s, "acc_extmag_rifle", true)
                local cap = w:GetCapacity()
                w:SetClip1(cap)
                w:Detach(s, true)
                I.SyncAmmo(p)
                local base = w:GetCapacity()
                expect(w:Clip1()).to.equal(base)
                expect(boxes(p, "smg1")).to.equal(cap - base)
                expect(p:GetAmmoCount("smg1")).to.equal(cap - base)
                -- an item saved with more rounds than its magazine now holds: the rest as boxes too
                reset(p)
                I.Equip(p, weaponItem("tacrp_m4", 40, util.TableToJSON({ a = {} })))
                I.SyncAmmo(p)
                expect(p:GetWeapon("tacrp_m4"):Clip1()).to.equal(base)
                expect(boxes(p, "smg1")).to.equal(40 - base)
                reset(p)
            end,
        },

        {
            name = "job items bound, a job's M4 that is no inventory item: a smaller magazine gives the job's rounds back to the loadout reserve, his own as boxes",
            when = function() return have() and DarkRP ~= nil and RPExtraTeams ~= nil end,
            async = true, timeout = 8,
            func = function()
                local p = testBot("ais_bot1")
                reset(p)
                p.AdvInvLoadoutRounds = nil
                local cfg, job = GAMEMODE.Config, RPExtraTeams[p:Team()]
                local dsw, jobWeapons = cfg.dropspawnedweapons, job.weapons
                cfg.dropspawnedweapons = false
                local list = {}
                for _, c in ipairs(jobWeapons or {}) do list[#list + 1] = c end
                list[#list + 1] = "tacrp_m4"
                job.weapons = list
                I.GiveRounds(p, "smg1", 1) I.SyncAmmo(p) -- (SMG1 is boxes)
                for _, cont in ipairs(I.PLAYER_CONTAINERS) do I.Set(p, cont, {}) end
                I.SyncAmmo(p)
                local w = p:Give("tacrp_m4", true) -- the job's, as its loadout gives it: no inventory item
                inHand(p, "tacrp_m4")
                local s = slotFor(w, "perk_extendedmag")
                w:Attach(s, "acc_extmag_rifle", true)
                local cap = w:GetCapacity()
                w:SetClip1(cap) -- the magazine it came with: the job's
                w:Detach(s, true)
                local base = w:GetCapacity()
                local d = cap - base
                local r = { jobBack = I.LoadoutRounds(p, "smg1"), jobBoxes = boxes(p, "smg1") }
                -- his own rounds loaded after the job's: they come back as boxes
                I.GiveRounds(p, "smg1", d)
                I.SyncAmmo(p)
                r.reserve = p:GetAmmoCount("smg1")
                timer.Simple(0.2, function() -- (out of the 2 ticks the reset's strip guards)
                w:SetClip1(0)
                w:Attach(s, "acc_extmag_rifle", true)
                p:SetAmmo(0, "smg1") -- a load: the job's d first, then his d
                w:SetClip1(2 * d)
                timer.Simple(0.2, function()
                    r.loadedOwn = boxes(p, "smg1")
                    w:SetClip1(cap) -- (and rounds the magazine came with: the job's)
                    w:Detach(s, true)
                    r.ownBoxes, r.ownLoadout = boxes(p, "smg1"), I.LoadoutRounds(p, "smg1")
                    cfg.dropspawnedweapons, job.weapons = dsw, jobWeapons
                    reset(p)
                    p.AdvInvLoadoutRounds = nil
                    expect(d > 0).to.beTrue()
                    expect(r.jobBack).to.equal(d)
                    expect(r.jobBoxes).to.equal(0)
                    expect(r.reserve).to.equal(2 * d)
                    expect(r.loadedOwn).to.equal(0)
                    expect(r.ownBoxes).to.equal(d)
                    expect(r.ownLoadout).to.equal(0)
                    done()
                end)
                end)
            end,
        },

        {
            name = "a munition change (M320 buckshot): the old round comes back as a box, unloading gives buckshot",
            when = have,
            func = function()
                local p = testBot("ais_bot1")
                reset(p)
                I.Equip(p, weaponItem("tacrp_m320", 1))
                local w = inHand(p, "tacrp_m320")
                expect(w:Clip1()).to.equal(1)
                local s = slotFor(w, "ammo_40mm")
                expect(s).to.exist()
                w:Attach(s, "ammo_40mm_buck", true)
                I.SyncAmmo(p)
                expect(w:Clip1()).to.equal(0)
                expect(boxes(p, "smg1_grenade")).to.equal(1)
                expect(string.lower(game.GetAmmoName(w:GetPrimaryAmmoType()))).to.equal("buckshot")
                -- loaded with buckshot from a box, taken off: the item says buckshot
                I.GiveRounds(p, "buckshot", 1)
                I.SyncAmmo(p)
                w:SetClip1(1)
                p:RemoveAmmo(1, "buckshot")
                local item = I.TakeOff(p, "RocketLauncher")
                expect(extra(item.x).am).to.equal("buckshot")
                expect(I.WeaponAmmo(item.id, item.c, item.x)).to.equal("buckshot")
                reset(p)
            end,
        },
        {
            name = "the player's autosaved loadout, drawn later, doesn't replace the item's attachments",
            when = have,
            async = true,
            timeout = 12,
            func = function()
                local p = testBot("ais_bot1")
                reset(p)
                I.Equip(p, weaponItem("tacrp_m4", 0))
                local w = inHand(p, "tacrp_m4")
                local s = slotFor(w, "perk_extendedmag")
                w:Attach(s, "acc_extmag_rifle", true)
                local item = I.TakeOff(p, "PrimaryWep")
                I.Equip(p, item)
                local w2 = p:GetWeapon("tacrp_m4")
                -- first drawn 6 s later: TacRP's client sends its autosave then (tacrp_receivepreset);
                -- read outside a message, every slot says "nothing", as an empty autosave would
                timer.Simple(6, function()
                    w2:ReceivePreset()
                    expect(w2.Attachments[s].Installed).to.equal("acc_extmag_rifle")
                    -- the player himself loading a preset in TacRP's menu still works
                    w2:SetCustomize(true)
                    w2:ReceivePreset()
                    w2:SetCustomize(false)
                    expect(w2.Attachments[s].Installed).to.beNil()
                    reset(p)
                    done()
                end)
            end,
        },

        {
            name = "a quick grenade is thrown with its item, and not once the item has gone while priming",
            when = have,
            async = true,
            timeout = 12,
            func = function()
                local p = testBot("ais_bot1")
                reset(p)
                I.Equip(p, weaponItem("tacrp_m4", 30))
                local w = inHand(p, "tacrp_m4")
                local nade = TacRP.QuickNades.flashbang
                I.GiveRounds(p, nade.Ammo, 2)
                I.SyncAmmo(p)
                p:SetNWInt("ti_nade", nade.Index)
                expect(p:GetAmmoCount(nade.Ammo)).to.equal(2)
                local thrown = 0
                hook.Add("OnEntityCreated", "AdvInvTest_TacRPNade", function(e)
                    if e:GetClass() == nade.GrenadeEnt then thrown = thrown + 1 end
                end)
                local function finish()
                    hook.Remove("OnEntityCreated", "AdvInvTest_TacRPNade")
                    for _, e in ipairs(ents.FindByClass(nade.GrenadeEnt)) do e:Remove() end
                end
                whenReady(w, function()
                    w:PrimeGrenade()
                    expect(w:GetPrimedGrenade()).to.beTrue()
                    timer.Simple(1.5, function() whenReady(w, function()
                        I.ReconcileGrenades(p)
                        expect(thrown).to.equal(1)
                        expect(boxes(p, nade.Ammo)).to.equal(1)
                        -- primed again, then the last one dropped on the ground at once
                        w:PrimeGrenade()
                        local primed = w:GetPrimedGrenade()
                        local it
                        for _, cont in ipairs(I.PLAYER_CONTAINERS) do
                            local items = I.Get(p, cont)
                            for k = #items, 1, -1 do
                                if items[k].id == I.GENERIC_AMMO and string.lower(items[k].c) == nade.Ammo then
                                    it = table.remove(items, k)
                                    I.MarkDirty(p, cont)
                                end
                            end
                        end
                        local ground = I.SpawnItem(it, p:GetPos() + p:GetForward() * 80 + Vector(0, 0, 20))
                        I.SyncAmmo(p)
                        timer.Simple(2, function()
                            I.ReconcileGrenades(p)
                            finish()
                            expect(primed).to.beTrue()
                            expect(thrown).to.equal(1)
                            expect(w:GetPrimedGrenade()).to.beFalse()
                            expect(IsValid(ground) and I.GroundCount(ground) or 0).to.equal(1)
                            expect(boxes(p, nade.Ammo)).to.equal(0)
                            expect(p:GetAmmoCount(nade.Ammo)).to.equal(0)
                            if IsValid(ground) then ground:Remove() end
                            reset(p)
                            done()
                        end)
                    end) end)
                end)
            end,
        },
        {
            name = "TacRP's ammo bag: the magazine it hands out becomes boxes (and its grenade an item)",
            when = have,
            async = true,
            timeout = 6,
            func = function()
                local p = testBot("ais_bot1")
                reset(p)
                -- (reset strips the reserve: the inventory ignores reserve changes for 2 ticks after)
                timer.Simple(0.2, function()
                    I.Equip(p, weaponItem("tacrp_m4", 0))
                    local w = inHand(p, "tacrp_m4")
                    local nade = w:GetGrenade()
                    local bag = ents.Create("tacrp_ammo")
                    bag:SetPos(p:GetPos() + p:GetForward() * 40 + Vector(0, 0, 10))
                    bag:Spawn()
                    expect(hook.Run("PlayerUse", p, bag)).toNot.equal(false)
                    bag:Use(p, p, USE_ON, 1)
                    -- (the inventory reads a reserve gain in PlayerAmmoChanged, on the player's next think)
                    timer.Simple(0.3, function()
                        I.ReconcileGrenades(p)
                        I.SyncAmmo(p)
                        expect(boxes(p, "smg1")).to.equal(w.ClipSize)
                        expect(p:GetAmmoCount("smg1")).to.equal(w.ClipSize)
                        local wantNade = TacRP.ConVars["resupply_grenades"]:GetBool() and nade.Ammo and 1 or 0
                        expect(boxes(p, nade.Ammo or "none")).to.equal(wantNade)
                        expect(IsValid(bag)).to.beFalse()
                        reset(p)
                        done()
                    end)
                end)
            end,
        },

        {
            name = "TacRP's grenade boxes: one grenade item each, no stray weapon",
            when = have,
            async = true,
            timeout = 6,
            func = function()
                local p = testBot("ais_bot1")
                reset(p)
                local box = ents.Create("tacrp_ammo_flashbang")
                box:SetPos(p:GetPos() + p:GetForward() * 40 + Vector(0, 0, 10))
                box:Spawn()
                box:Use(p, p, USE_ON, 1)
                timer.Simple(0.5, function()
                    I.ReconcileGrenades(p)
                    I.SyncAmmo(p)
                    expect(boxes(p, "ti_flashbang")).to.equal(1)
                    expect(p:GetAmmoCount("ti_flashbang")).to.equal(1)
                    -- its weapon (the grenade in hand) is the item's, not an inventory weapon of its own
                    for _, cat in ipairs(I.WeaponCat) do
                        expect(p:GetNWString(cat .. "Class", "")).toNot.equal("tacrp_nade_flashbang")
                    end
                    expect(#stored(p, "tacrp_nade_flashbang")).to.equal(0)
                    reset(p)
                    done()
                end)
            end,
        },

        {
            name = "the frag grenade box: a Half-Life 2 grenade item, its TacRP weapon not an inventory weapon",
            when = have,
            async = true,
            timeout = 6,
            func = function()
                local p = testBot("ais_bot1")
                reset(p)
                local box = ents.Create("tacrp_ammo_frag")
                box:SetPos(p:GetPos() + p:GetForward() * 40 + Vector(0, 0, 10))
                box:Spawn()
                box:Use(p, p, USE_ON, 1)
                timer.Simple(0.5, function()
                    I.ReconcileGrenades(p)
                    I.SyncAmmo(p)
                    expect(boxes(p, "Grenade")).to.equal(1)
                    local slots = {}
                    for _, cat in ipairs(I.WeaponCat) do
                        local c = p:GetNWString(cat .. "Class", "")
                        if c ~= "" then slots[#slots + 1] = cat .. "=" .. c end
                    end
                    expect(table.concat(slots, ",")).to.equal("")
                    expect(#stored(p, "tacrp_nade_frag")).to.equal(0)
                    reset(p)
                    done()
                end)
            end,
        },

        {
            name = "surplus rounds given back after a shot become boxes (and nothing outside a shot)",
            when = have,
            async = true,
            timeout = 6,
            func = function()
                local p = testBot("ais_bot1")
                reset(p)
                -- (reset strips the reserve: the inventory ignores reserve changes for 2 ticks after)
                timer.Simple(0.2, function()
                    I.Equip(p, weaponItem("tacrp_m4", 30))
                    local w = inHand(p, "tacrp_m4")
                    local s = slotFor(w, "ammo_rifle")
                    w:Attach(s, "ammo_surplus", true)
                    expect(w.Attachments[s].Installed).to.equal("ammo_surplus")
                    I.SyncAmmo(p)
                    local realRandom = math.random
                    -- (the refund every time, of the most rounds)
                    math.random = function(a, b) if a == nil then return 0 end return b or a end
                    local ok, err = pcall(function()
                        w:RunHook("Hook_PreShoot")
                        w:RunHook("Hook_PostShoot")
                    end)
                    math.random = realRandom
                    expect(ok).to.beTrue()
                    local n = w:GetValue("AmmoPerShot") or 1
                    timer.Simple(0.3, function()
                        I.SyncAmmo(p)
                        expect(boxes(p, "smg1")).to.equal(n)
                        -- the same gain with no shot: not a refund, not kept
                        math.random = function(a, b) if a == nil then return 0 end return b or a end
                        pcall(function() w:RunHook("Hook_PostShoot") end)
                        math.random = realRandom
                        timer.Simple(0.3, function()
                            I.SyncAmmo(p)
                            expect(boxes(p, "smg1")).to.equal(n)
                            expect(p:GetAmmoCount("smg1")).to.equal(n)
                            reset(p)
                            done()
                        end)
                    end)
                end)
            end,
        },

        {
            name = "a thrown knife picked up again gives its bolt back as a box",
            when = have,
            async = true,
            timeout = 6,
            func = function()
                local p = testBot("ais_bot1")
                reset(p)
                -- (reset strips the reserve: the inventory ignores reserve changes for 2 ticks after)
                timer.Simple(0.2, function()
                    I.Equip(p, weaponItem("tacrp_knife", 0))
                    local knife = inHand(p, "tacrp_knife")
                    local proj = ents.Create("tacrp_proj_knife")
                    proj:SetPos(p:GetPos() + Vector(0, 0, 40))
                    proj:Spawn()
                    proj.HasAmmo = true
                    proj.Inflictor = knife
                    proj:Touch(p)
                    timer.Simple(0.3, function()
                        I.SyncAmmo(p)
                        expect(boxes(p, "xbowbolt")).to.equal(1)
                        expect(p:GetAmmoCount("xbowbolt")).to.equal(1)
                        if IsValid(proj) then proj:Remove() end
                        reset(p)
                        done()
                    end)
                end)
            end,
        },

        {
            name = "a pair of pistols: the second magazine stays with the item, never a box",
            when = have,
            func = function()
                local p = testBot("ais_bot1")
                reset(p)
                I.Equip(p, weaponItem("tacrp_mtx_dual", 7))
                local w = inHand(p, "tacrp_mtx_dual")
                expect(w:GetValue("DualAkimbo")).to.beTrue()
                w:SetClip2(5)
                local item = I.TakeOff(p, "SecondaryWep")
                I.SyncAmmo(p)
                expect(item.r).to.equal(7)
                expect(extra(item.x).c2).to.equal(5)
                expect(boxes(p, "pistol")).to.equal(0)
                I.Equip(p, item)
                local w2 = p:GetWeapon("tacrp_mtx_dual")
                expect(w2:Clip1()).to.equal(7)
                expect(w2:Clip2()).to.equal(5)
                I.SyncAmmo(p)
                expect(boxes(p, "pistol")).to.equal(0)
                reset(p)
            end,
        },

        {
            name = "a weapon of a class he already holds, picked up by the engine: no free magazine",
            when = have,
            async = true,
            timeout = 6,
            func = function()
                local p = testBot("ais_bot1")
                reset(p)
                I.Equip(p, weaponItem("tacrp_m4", 10))
                local loose = ents.Create("tacrp_m4")
                loose:SetPos(p:GetPos() + Vector(0, 0, 30))
                loose:Spawn()
                timer.Simple(0.2, function()
                    p:PickupWeapon(loose, true)
                    timer.Simple(0.2, function()
                        I.SyncAmmo(p)
                        expect(p:GetAmmoCount("smg1")).to.equal(0)
                        expect(boxes(p, "smg1")).to.equal(0)
                        expect(p:GetWeapon("tacrp_m4"):Clip1()).to.equal(10)
                        if IsValid(loose) then loose:Remove() end
                        reset(p)
                        done()
                    end)
                end)
            end,
        },

        {
            name = "DarkRP's /drop: the dropped weapon keeps its attachments and magazine, picked up once",
            when = function() return have() and FindMetaTable("Player").dropDRPWeapon ~= nil end,
            async = true,
            timeout = 8,
            func = function()
                local p, q = testBot("ais_bot1"), testBot("ais_bot2")
                reset(p) reset(q)
                I.Equip(p, weaponItem("tacrp_m4", 0))
                local w = inHand(p, "tacrp_m4")
                local s = slotFor(w, "perk_extendedmag")
                w:Attach(s, "acc_extmag_rifle", true)
                w:SetClip1(33)
                timer.Simple(0.3, function()
                    p:dropDRPWeapon(w)
                    timer.Simple(0.5, function()
                        expect(p:GetNWString("PrimaryWepClass", "")).to.equal("")
                        local dropped
                        for _, e in ipairs(ents.FindByClass("spawned_weapon")) do
                            if not e:IsMarkedForDeletion() and e.GetWeaponClass and e:GetWeaponClass() == "tacrp_m4" then dropped = e end
                        end
                        expect(IsValid(dropped)).to.beTrue()
                        q:SetPos(dropped:GetPos() + Vector(0, 40, 10))
                        q.AdvInvUseDelay = nil
                        I.Use(q, dropped)
                        timer.Simple(0.3, function()
                            local w2 = q:GetWeapon("tacrp_m4")
                            local it = stored(q, "tacrp_m4")[1]
                            if IsValid(w2) then
                                expect(w2.Attachments[s].Installed).to.equal("acc_extmag_rifle")
                                expect(w2:Clip1()).to.equal(33)
                            else
                                expect(it).to.exist()
                                expect(extra(it.x).a[s]).to.equal("acc_extmag_rifle")
                                expect(it.r).to.equal(33)
                            end
                            expect(live("spawned_weapon")).to.equal(0)
                            I.SyncAmmo(q)
                            expect(boxes(q, "smg1")).to.equal(0)
                            expect(TacRP:PlayerGetAtts(p, "acc_extmag_rifle") <= 1 or TacRP.ConVars["free_atts"]:GetBool()).to.beTrue()
                            reset(p) reset(q)
                            done()
                        end)
                    end)
                end)
            end,
        },
        {
            name = "death, everything on the body (3), the inventory's hooks first: the gun that fell and the holstered one keep their state, the primed grenade is one item less",
            when = have,
            async = true,
            timeout = 14,
            func = armedDeath(3, function(p, s, thrown, restore)
                expect(thrown()).to.equal(1)
                local body = p.AdvInvLastBody
                expect(IsValid(body)).to.beTrue()
                expect(body.AdvInvSlots.PrimaryWep).to.beNil()
                local pistol = body.AdvInvSlots.SecondaryWep
                expect(pistol and pistol.c).to.equal("tacrp_p250")
                expect(pistol.r).to.equal(12)
                expect(boxes(body, "ti_flashbang")).to.equal(1)
                -- the rifle in his hands fell: once, as the item, with its state
                expect(live("tacrp_m4")).to.equal(1)
                local fallen
                for _, e in ipairs(ents.FindByClass("tacrp_m4")) do if not IsValid(e:GetOwner()) then fallen = e end end
                local it = I.ItemFromEntity(fallen)
                expect(it.r).to.equal(33)
                expect(extra(it.x).a[s]).to.equal("acc_extmag_rifle")
                -- a looter beside them takes both: one of each, the same state
                local q = testBot("ais_bot2")
                reset(q)
                timer.Simple(0.2, function()
                    q:SetPos(fallen:GetPos() + Vector(0, 40, 10))
                    expect(I.Equip(q, pistol)).to.beTrue()
                    I.BodyClear(body, "SecondaryWep")
                    q.AdvInvUseDelay = nil
                    I.Use(q, fallen)
                    timer.Simple(0.3, function()
                        local w = q:GetWeapon("tacrp_m4")
                        expect(IsValid(w)).to.beTrue()
                        expect(w.Attachments[s].Installed).to.equal("acc_extmag_rifle")
                        expect(w:Clip1()).to.equal(33)
                        expect(q:GetWeapon("tacrp_p250"):Clip1()).to.equal(12)
                        expect(live("tacrp_m4")).to.equal(1)
                        expect(live("tacrp_p250")).to.equal(1)
                        reset(q)
                        restore()
                        done()
                    end)
                end)
            end, "inventory"),
        },

        {
            name = "death, everything on the body (3), TacRP's hook first: the gun that fell and the holstered one keep their state, the primed grenade is one item less",
            when = have,
            async = true,
            timeout = 14,
            func = armedDeath(3, function(p, s, thrown, restore)
                expect(thrown()).to.equal(1)
                local body = p.AdvInvLastBody
                expect(IsValid(body)).to.beTrue()
                expect(body.AdvInvSlots.PrimaryWep).to.beNil()
                local pistol = body.AdvInvSlots.SecondaryWep
                expect(pistol and pistol.c).to.equal("tacrp_p250")
                expect(pistol.r).to.equal(12)
                expect(boxes(body, "ti_flashbang")).to.equal(1)
                -- the rifle in his hands fell: once, as the item, with its state
                expect(live("tacrp_m4")).to.equal(1)
                local fallen
                for _, e in ipairs(ents.FindByClass("tacrp_m4")) do if not IsValid(e:GetOwner()) then fallen = e end end
                local it = I.ItemFromEntity(fallen)
                expect(it.r).to.equal(33)
                expect(extra(it.x).a[s]).to.equal("acc_extmag_rifle")
                -- a looter beside them takes both: one of each, the same state
                local q = testBot("ais_bot2")
                reset(q)
                timer.Simple(0.2, function()
                    q:SetPos(fallen:GetPos() + Vector(0, 40, 10))
                    expect(I.Equip(q, pistol)).to.beTrue()
                    I.BodyClear(body, "SecondaryWep")
                    q.AdvInvUseDelay = nil
                    I.Use(q, fallen)
                    timer.Simple(0.3, function()
                        local w = q:GetWeapon("tacrp_m4")
                        expect(IsValid(w)).to.beTrue()
                        expect(w.Attachments[s].Installed).to.equal("acc_extmag_rifle")
                        expect(w:Clip1()).to.equal(33)
                        expect(q:GetWeapon("tacrp_p250"):Clip1()).to.equal(12)
                        expect(live("tacrp_m4")).to.equal(1)
                        expect(live("tacrp_p250")).to.equal(1)
                        reset(q)
                        restore()
                        done()
                    end)
                end)
            end, "tacrp"),
        },

        {
            name = "death, contents on the body (1): the guns come back at the spawn with their state, the grenade left is on the body",
            when = have,
            async = true,
            timeout = 14,
            func = armedDeath(1, function(p, s, thrown, restore)
                expect(thrown()).to.equal(1)
                local body = p.AdvInvLastBody
                expect(IsValid(body) and boxes(body, "ti_flashbang") or -1).to.equal(1)
                expect(live("tacrp_m4")).to.equal(0) -- (the one that fell is his: given back at the spawn)
                p:Spawn()
                timer.Simple(0.6, function()
                    local w = p:GetWeapon("tacrp_m4")
                    expect(IsValid(w)).to.beTrue()
                    expect(w.Attachments[s].Installed).to.equal("acc_extmag_rifle")
                    expect(w:Clip1()).to.equal(33)
                    expect(p:GetWeapon("tacrp_p250"):Clip1()).to.equal(12)
                    expect(boxes(p, "ti_flashbang")).to.equal(0)
                    expect(live("tacrp_m4")).to.equal(1)
                    restore()
                    done()
                end)
            end),
        },

        {
            name = "death, nothing on the body (0): all given back at the spawn, the primed grenade one item less",
            when = have,
            async = true,
            timeout = 14,
            func = armedDeath(0, function(p, s, thrown, restore)
                expect(thrown()).to.equal(1)
                p:Spawn()
                timer.Simple(0.6, function()
                    local w = p:GetWeapon("tacrp_m4")
                    expect(IsValid(w)).to.beTrue()
                    expect(w.Attachments[s].Installed).to.equal("acc_extmag_rifle")
                    expect(w:Clip1()).to.equal(33)
                    expect(p:GetWeapon("tacrp_p250"):Clip1()).to.equal(12)
                    I.ReconcileGrenades(p)
                    expect(boxes(p, "ti_flashbang")).to.equal(1)
                    expect(live("tacrp_m4")).to.equal(1)
                    restore()
                    done()
                end)
            end),
        },
        {
            name = "a grenade item taken in hand: thrown from TacRP's grenade weapon, one item less",
            when = have,
            async = true,
            timeout = 10,
            func = function()
                local p = testBot("ais_bot1")
                reset(p)
                local thrown = 0
                local nade = TacRP.QuickNades.flashbang
                timer.Simple(0.2, function()
                    I.GiveRounds(p, nade.Ammo, 2)
                    I.SyncAmmo(p)
                    local it
                    for _, x in ipairs(I.Get(p, "Uniform")) do if x.id == I.GENERIC_AMMO and string.lower(x.c) == nade.Ammo then it = x end end
                    expect(it).to.exist()
                    I.UseItem(p, it)
                    timer.Simple(0.3, function()
                        local w = p:GetActiveWeapon()
                        expect(IsValid(w) and w:GetClass()).to.equal("tacrp_nade_flashbang")
                        hook.Add("OnEntityCreated", "AdvInvTest_TacRPHand", function(e)
                            if e:GetClass() == nade.GrenadeEnt then thrown = thrown + 1 end
                        end)
                        whenReady(w, function()
                            w:PrimeGrenade()
                            timer.Simple(2, function()
                                hook.Remove("OnEntityCreated", "AdvInvTest_TacRPHand")
                                for _, e in ipairs(ents.FindByClass(nade.GrenadeEnt)) do e:Remove() end
                                I.ReconcileGrenades(p)
                                I.SyncAmmo(p)
                                expect(thrown).to.equal(1)
                                expect(boxes(p, nade.Ammo)).to.equal(1)
                                expect(p:GetAmmoCount(nade.Ammo)).to.equal(1)
                                reset(p)
                                done()
                            end)
                        end)
                    end)
                end)
            end,
        },

        {
            name = "TacRP's own drop of the grenade in hand: its box on the ground, one item less; picked up, one more",
            when = have,
            async = true,
            timeout = 10,
            func = function()
                local p = testBot("ais_bot1")
                reset(p)
                local nade = TacRP.QuickNades.flashbang
                timer.Simple(0.2, function()
                    I.GiveRounds(p, nade.Ammo, 2)
                    I.SyncAmmo(p)
                    local it
                    for _, x in ipairs(I.Get(p, "Uniform")) do if x.id == I.GENERIC_AMMO and string.lower(x.c) == nade.Ammo then it = x end end
                    I.UseItem(p, it)
                    timer.Simple(0.3, function()
                        local w = p:GetActiveWeapon()
                        expect(IsValid(w) and w:GetClass()).to.equal("tacrp_nade_flashbang")
                        local before = live(nade.AmmoEnt)
                        TacRP.DropWeapon(p, w)
                        timer.Simple(0.3, function()
                            I.ReconcileGrenades(p)
                            I.SyncAmmo(p)
                            expect(live(nade.AmmoEnt)).to.equal(before + 1)
                            expect(boxes(p, nade.Ammo)).to.equal(1)
                            local box
                            for _, e in ipairs(ents.FindByClass(nade.AmmoEnt)) do if not e:IsMarkedForDeletion() then box = e end end
                            box:Use(p, p, USE_ON, 1)
                            timer.Simple(0.3, function()
                                I.ReconcileGrenades(p)
                                I.SyncAmmo(p)
                                expect(boxes(p, nade.Ammo)).to.equal(2)
                                expect(live(nade.AmmoEnt)).to.equal(before)
                                for _, cat in ipairs(I.WeaponCat) do
                                    expect(p:GetNWString(cat .. "Class", "")).toNot.equal("tacrp_nade_flashbang")
                                end
                                reset(p)
                                done()
                            end)
                        end)
                    end)
                end)
            end,
        },
        {
            name = "TacRP's weapon limit (tacrp_slot_limit 1): the inventory's slot weapons are all given, none dropped",
            when = have,
            async = true,
            timeout = 8,
            func = function()
                local p = testBot("ais_bot1")
                local limit, drop = GetConVar("tacrp_slot_limit"):GetString(), GetConVar("tacrp_allowdrop"):GetString()
                local function restore()
                    RunConsoleCommand("tacrp_slot_limit", limit)
                    RunConsoleCommand("tacrp_allowdrop", drop)
                end
                local function try(allowdrop, next)
                    reset(p)
                    RunConsoleCommand("tacrp_slot_limit", "1")
                    RunConsoleCommand("tacrp_allowdrop", allowdrop)
                    timer.Simple(0.3, function()
                        -- (the Stinger's menu slot is a rifle's: TacRP counts both in its slot 2)
                        expect(I.Equip(p, weaponItem("tacrp_m4", 30))).to.beTrue()
                        expect(I.Equip(p, weaponItem("tacrp_ex_stinger", 1))).to.beTrue()
                        timer.Simple(0.4, function()
                            expect(IsValid(p:GetWeapon("tacrp_m4"))).to.beTrue()
                            expect(IsValid(p:GetWeapon("tacrp_ex_stinger"))).to.beTrue()
                            expect(p:GetNWString("PrimaryWepClass", "")).to.equal("tacrp_m4")
                            expect(live("spawned_weapon")).to.equal(0)
                            next()
                        end)
                    end)
                end
                try("1", function() try("0", function()
                    -- a weapon from outside the inventory: still TacRP's rule (refused with its drop off)
                    local extra = p:Give("tacrp_mp5", true)
                    expect(IsValid(extra) and extra:GetOwner() == p).to.beFalse()
                    restore()
                    reset(p)
                    done()
                end) end)
            end,
        },

        {
            name = "attachments not free (tacrp_free_atts 0, tacrp_lock_atts 0): off into the player's own and back on, never twice",
            when = have,
            async = true,
            timeout = 6,
            func = function()
                local p = testBot("ais_bot1")
                local free, lock = GetConVar("tacrp_free_atts"):GetString(), GetConVar("tacrp_lock_atts"):GetString()
                RunConsoleCommand("tacrp_free_atts", "0")
                RunConsoleCommand("tacrp_lock_atts", "0")
                reset(p)
                p.TacRP_AttInv = {}
                local ATT = "acc_extmag_rifle"
                timer.Simple(0.3, function()
                    local s = slotFor(weapons.Get("tacrp_m4"), "perk_extendedmag")
                    local function total(w, item)
                        local on = (IsValid(w) and w.Attachments[s].Installed == ATT) and 1 or 0
                        local kept = (item and extra(item.x) and extra(item.x).a[s] == ATT) and 1 or 0
                        return on + kept + TacRP:PlayerGetAtts(p, ATT)
                    end
                    -- a looted rifle with an extended magazine (the player owns none)
                    I.Equip(p, weaponItem("tacrp_m4", 0, util.TableToJSON({ a = { [s] = ATT } })))
                    local w = inHand(p, "tacrp_m4")
                    expect(w.Attachments[s].Installed).to.equal(ATT)
                    expect(total(w)).to.equal(1)
                    w:Detach(s, true)
                    expect(TacRP:PlayerGetAtts(p, ATT)).to.equal(1)
                    expect(total(w)).to.equal(1)
                    local item = I.TakeOff(p, "PrimaryWep")
                    expect(total(nil, item)).to.equal(1)
                    I.Equip(p, item)
                    local w2 = inHand(p, "tacrp_m4")
                    w2:Attach(s, ATT, true)
                    expect(w2.Attachments[s].Installed).to.equal(ATT)
                    expect(TacRP:PlayerGetAtts(p, ATT)).to.equal(0)
                    local item2 = I.TakeOff(p, "PrimaryWep")
                    expect(total(nil, item2)).to.equal(1)
                    -- equipped again: on from the item, nothing taken from his own
                    I.Equip(p, item2)
                    expect(p:GetWeapon("tacrp_m4").Attachments[s].Installed).to.equal(ATT)
                    expect(TacRP:PlayerGetAtts(p, ATT)).to.equal(0)
                    RunConsoleCommand("tacrp_free_atts", free)
                    RunConsoleCommand("tacrp_lock_atts", lock)
                    p.TacRP_AttInv = {}
                    reset(p)
                    done()
                end)
            end,
        },

        {
            name = "C4 charges thrown with the quick throw come out of their boxes",
            when = have,
            async = true,
            timeout = 10,
            func = function()
                local p = testBot("ais_bot1")
                reset(p)
                local nade = TacRP.QuickNades.c4
                local thrown = 0
                timer.Simple(0.2, function()
                    I.Equip(p, weaponItem("tacrp_m4", 30))
                    local w = inHand(p, "tacrp_m4")
                    I.GiveRounds(p, nade.Ammo, 2)
                    I.SyncAmmo(p)
                    expect(p:GetAmmoCount(nade.Ammo)).to.equal(2)
                    p:SetNWInt("ti_nade", nade.Index)
                    hook.Add("OnEntityCreated", "AdvInvTest_TacRPC4", function(e)
                        if e:GetClass() == nade.GrenadeEnt then thrown = thrown + 1 end
                    end)
                    whenReady(w, function()
                        w:PrimeGrenade()
                        timer.Simple(2.5, function()
                            hook.Remove("OnEntityCreated", "AdvInvTest_TacRPC4")
                            for _, e in ipairs(ents.FindByClass(nade.GrenadeEnt)) do e:Remove() end
                            I.SyncAmmo(p)
                            expect(thrown).to.equal(1)
                            expect(boxes(p, nade.Ammo)).to.equal(1)
                            expect(p:GetAmmoCount(nade.Ammo)).to.equal(1)
                            reset(p)
                            done()
                        end)
                    end)
                end)
            end,
        },

        {
            name = "the RPG-7's improvised warhead given back after a shot becomes a box",
            when = have,
            async = true,
            timeout = 6,
            func = function()
                local p = testBot("ais_bot1")
                reset(p)
                timer.Simple(0.2, function()
                    I.Equip(p, weaponItem("tacrp_rpg7", 1))
                    local w = inHand(p, "tacrp_rpg7")
                    local s = slotFor(w, "ammo_rpg")
                    expect(s).to.exist()
                    w:Attach(s, "ammo_rpg_improvised", true)
                    I.SyncAmmo(p)
                    local ammo = game.GetAmmoName(w:GetPrimaryAmmoType())
                    local before = boxes(p, ammo)
                    local realRandom = math.random
                    math.random = function(a, b) if a == nil then return 0 end return b or a end
                    local ok = pcall(function()
                        w:RunHook("Hook_PreShootEnt")
                        w:RunHook("Hook_PostShootEnt")
                    end)
                    math.random = realRandom
                    expect(ok).to.beTrue()
                    timer.Simple(0.3, function()
                        I.SyncAmmo(p)
                        -- (a rocket doesn't fit bare pockets: its box lies at his feet, and isn't in his
                        -- reserve too)
                        local lying = 0
                        local cls = I.IDClass[I.AmmoBoxFor(ammo)]
                        for _, e in ipairs(ents.FindInSphere(p:GetPos(), 200)) do
                            if e:GetClass() == cls and not e:IsMarkedForDeletion() then lying = lying + I.GroundCount(e) end
                        end
                        expect(boxes(p, ammo) + lying).to.equal(before + (w:GetValue("AmmoPerShot") or 1))
                        expect(p:GetAmmoCount(ammo)).to.equal(boxes(p, ammo))
                        for _, e in ipairs(ents.FindByClass(cls)) do e:Remove() end
                        reset(p)
                        done()
                    end)
                end)
            end,
        },

        {
            name = "a police-biocoded weapon stays biocoded through the inventory",
            when = have,
            func = function()
                local p = testBot("ais_bot1")
                reset(p)
                I.Equip(p, weaponItem("tacrp_p250", 12))
                p:GetWeapon("tacrp_p250"):SetNWBool("TacRP_PoliceBiocode", true)
                local item = I.TakeOff(p, "SecondaryWep")
                expect(extra(item.x).pb).to.beTrue()
                I.Equip(p, item)
                expect(p:GetWeapon("tacrp_p250"):GetNWBool("TacRP_PoliceBiocode")).to.beTrue()
                reset(p)
            end,
        },

        {
            name = "DarkRP's pocket: a dropped TacRP weapon pocketed and dropped again keeps its attachments",
            when = function() return have() and FindMetaTable("Player").addPocketItem ~= nil end,
            async = true,
            timeout = 8,
            func = function()
                local p = testBot("ais_bot1")
                reset(p)
                timer.Simple(0.2, function()
                    I.Equip(p, weaponItem("tacrp_m4", 0))
                    local w = inHand(p, "tacrp_m4")
                    local s = slotFor(w, "perk_extendedmag")
                    w:Attach(s, "acc_extmag_rifle", true)
                    w:SetClip1(33)
                    timer.Simple(0.3, function()
                        p:dropDRPWeapon(w)
                        timer.Simple(0.3, function()
                            local dropped
                            for _, e in ipairs(ents.FindByClass("spawned_weapon")) do if not e:IsMarkedForDeletion() then dropped = e end end
                            expect(IsValid(dropped)).to.beTrue()
                            -- (as a player does: his own dropped weapon, looked at within reach; DarkRP's
                            -- prop protection leaves a dropped weapon nobody's, a server's may not)
                            if dropped.CPPISetOwner then dropped:CPPISetOwner(p) end
                            p:SetEyeAngles((dropped:WorldSpaceCenter() - p:EyePos()):Angle())
                            expect(hook.Call("canPocket", GAMEMODE, p, dropped)).to.beTrue()
                            local id = p:addPocketItem(dropped)
                            timer.Simple(0.2, function()
                                local back = p:dropPocketItem(id)
                                timer.Simple(0.3, function()
                                    back:SetPos(p:GetPos() + p:GetForward() * 30 + Vector(0, 0, 20))
                                    p.AdvInvUseDelay = nil
                                    I.Use(p, back)
                                    timer.Simple(0.3, function()
                                        local w2 = p:GetWeapon("tacrp_m4")
                                        expect(IsValid(w2)).to.beTrue()
                                        expect(w2.Attachments[s].Installed).to.equal("acc_extmag_rifle")
                                        expect(w2:Clip1()).to.equal(33)
                                        expect(live("spawned_weapon")).to.equal(0)
                                        reset(p)
                                        done()
                                    end)
                                end)
                            end)
                        end)
                    end)
                end)
            end,
        },
    },
}
