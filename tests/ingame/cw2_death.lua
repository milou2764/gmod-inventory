--[[
    AIS x CW 2.0: the quick grenade a dying player was throwing (CW 2.0's DoPlayerDeath hook drops it,
    live, from the CW 2.0 weapon still in his hands), in both orders of the death hooks: the inventory
    takes the weapon in hand off at death (advinv_death_drop 2 and 3), so CW 2.0's hook must run first
    (I.DeathHookFirst, sv_death.lua). Run: supermarket/tools devkit/gmodtest.py test cw2_death
--]]
local I = AdvInv
local CW_HOOK = "CustomizableWeaponry.quickGrenade.DoPlayerDeathCallback"
local AMMO = "Frag Grenades"

local function have()
    return istable(CustomizableWeaponry) and weapons.GetStored("cw_ar15") ~= nil and I.DeathFirstDone ~= nil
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

local function boxes(holder, ammo)
    local n = 0
    for _, cont in ipairs(I.PLAYER_CONTAINERS) do
        for _, it in ipairs(I.Get(holder, cont)) do
            local info = I.Info(it.id, it.c)
            if info.isBox and info.ammo and string.lower(info.ammo) == string.lower(ammo) then n = n + (it.r or 0) end
        end
    end
    return n
end

-- the inventory's death hooks first, or CW 2.0's (one hook calling them in that order)
local NAMES = { "AdvInv_DeathBody", "AdvInv_Grenades", CW_HOOK }
local function forceOrder(cwFirst)
    local t = hook.GetTable().DoPlayerDeath
    local saved = {}
    for _, name in ipairs(NAMES) do saved[name] = t[name] hook.Remove("DoPlayerDeath", name) end
    local order = cwFirst and { CW_HOOK, "AdvInv_DeathBody", "AdvInv_Grenades" } or NAMES
    hook.Add("DoPlayerDeath", "AdvInvTest_CW2Order", function(...)
        for _, name in ipairs(order) do if saved[name] then saved[name](...) end end
    end)
    return function()
        hook.Remove("DoPlayerDeath", "AdvInvTest_CW2Order")
        for name, f in pairs(saved) do hook.Add("DoPlayerDeath", name, f) end
    end
end

local function throwingDeath(cwFirst)
    return function()
        local oldMode = GetConVar("advinv_death_drop"):GetInt()
        RunConsoleCommand("advinv_death_drop", "3")
        local unorder = forceOrder(cwFirst)
        local thrown = 0
        hook.Add("OnEntityCreated", "AdvInvTest_CW2Nade", function(e)
            if e:GetClass() == "cw_grenade_thrown" or e:GetClass() == "cw_grenade_unthrown" then thrown = thrown + 1 end
        end)
        local function restore()
            unorder()
            hook.Remove("OnEntityCreated", "AdvInvTest_CW2Nade")
            RunConsoleCommand("advinv_death_drop", tostring(oldMode))
            for _, c in ipairs({ "cw_grenade_thrown", "cw_grenade_unthrown", "cw_ar15" }) do
                for _, e in ipairs(ents.FindByClass(c)) do
                    -- (a live grenade too, its thrower's or not: else it goes off later, after the bot
                    -- is gone, and CW 2.0's BlastDamage errors on the missing attacker)
                    if c ~= "cw_ar15" or not IsValid(e:GetOwner()) then e:Remove() end
                end
            end
            for body in pairs(I.Bodies or {}) do if IsValid(body) then body:Remove() end end
        end
        local p = testBot("ais_bot1")
        if not p:Alive() then p:Spawn() end
        I.Clear(p)
        p:StripWeapons()
        p:StripAmmo()
        for _, cont in ipairs(I.PLAYER_CONTAINERS) do I.Set(p, cont, {}) end
        timer.Simple(0.3, function()
            I.Equip(p, { id = I.GENERIC_WEAPON, c = "cw_ar15", r = 20 })
            I.GiveRounds(p, AMMO, 2)
            I.SyncAmmo(p)
            local w = p:GetWeapon("cw_ar15")
            p:SetActiveWeapon(w)
            timer.Simple(0.5, function()
                -- half a second into a quick grenade throw (cw_quickgrenade.lua: live, droppable)
                w.canDropGrenade, w.liveGrenade = true, true
                p:Kill()
                timer.Simple(0.5, function()
                    local ok, err = pcall(function()
                        local body = p.AdvInvLastBody
                        expect(thrown).to.equal(1)
                        expect((IsValid(body) and boxes(body, AMMO) or 0) + boxes(p, AMMO)).to.equal(1)
                    end)
                    restore()
                    if not ok then error(err) end
                    done()
                end)
            end)
        end)
    end
end

return {
    groupName = "AIS x CW 2.0 deaths",
    cases = {
        {
            name = "a quick grenade being thrown at death drops live, one item less (the inventory's hooks first)",
            when = have, async = true, timeout = 6,
            func = throwingDeath(false),
        },
        {
            name = "a quick grenade being thrown at death drops live, one item less (CW 2.0's hook first)",
            when = have, async = true, timeout = 6,
            func = throwingDeath(true),
        },
    },
}
