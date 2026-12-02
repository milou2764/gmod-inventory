--[[
    Weapon bases that give munition with each new copy of a weapon, in the real engine (GLuaTest,
    dedicated test server). Run: supermarket/tools devkit/gmodtest.py test first_copy
    ArcCW and ARC9 give their capacity x arccw_/arc9_mult_defaultammo at a copy's first draw (outside
    DarkRP), FA:S 2 its extra magazines when a copy is equipped. Taking a weapon out of its inventory
    slot and back makes a new copy: with that gift, munition grew at each trip (Workshop report,
    29/11, ArcCW). The guns here are imitations written for this test: each gives its gift as one of
    those bases does, through the same field (ForceDefaultAmmo, ExtraMags), so no Workshop code runs.
    A copy the inventory gives brings nothing (sv_containers.lua, AdvInv_OwnCopy); one given by code
    (the spawn menu, a loadout) keeps the base's gift.
--]]
local I = AdvInv
local CAP, AMMO = 20, "AR2"

local function register(class, def)
    local SW = {
        Base = "weapon_base", PrintName = class, HoldType = "ar2", Slot = 2, Spawnable = false,
        ViewModel = "models/weapons/c_smg1.mdl", WorldModel = "models/weapons/w_smg1.mdl",
        Primary = { ClipSize = CAP, DefaultClip = 0, Automatic = true, Ammo = AMMO },
        Secondary = { ClipSize = -1, DefaultClip = -1, Automatic = false, Ammo = "none" },
    }
    for k, v in pairs(def) do SW[k] = v end
    weapons.Register(SW, class)
end

-- ArcCW (arccw_base sh_deploy.lua, InitialDefaultClip): at the first draw
register("zz_test_gift_draw", {
    UnReady = true,
    Deploy = function(self)
        if self.UnReady then
            local o = self:GetOwner()
            if IsValid(o) and o:IsPlayer() then
                if self.ForceDefaultAmmo then o:GiveAmmo(self.ForceDefaultAmmo, self.Primary.Ammo)
                else o:GiveAmmo(self:GetMaxClip1() * 3, self.Primary.Ammo) end
            end
            self.UnReady = false
        end
        return true
    end,
})

-- ARC9 (arc9_base sh_init.lua, Initialize then InitialDefaultClip 0.4 s later)
register("zz_test_gift_timer", {
    Initialize = function(self)
        self:SetHoldType(self.HoldType)
        timer.Simple(0.4, function()
            if not IsValid(self) then return end
            local o = self:GetOwner()
            if not (IsValid(o) and o:IsPlayer()) then return end
            if self.ForceDefaultAmmo ~= nil then
                local amt = math.max(0, math.floor(tonumber(self.ForceDefaultAmmo) or 0))
                if amt > 0 then o:GiveAmmo(amt, self.Primary.Ammo) end
            else
                o:GiveAmmo(self:GetMaxClip1() * 3, self.Primary.Ammo)
            end
        end)
    end,
})

-- FA:S 2 (fas2_base shared.lua, Equip)
register("zz_test_gift_equip", {
    ExtraMags = 3,
    Equip = function(self)
        if self.ExtraMags then self:GetOwner():GiveAmmo(self.ExtraMags * self.Primary.ClipSize, self.Primary.Ammo) end
    end,
})

local GUNS = { "zz_test_gift_draw", "zz_test_gift_timer", "zz_test_gift_equip" }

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
    I.SyncAmmo(p)
end

local function boxes(p)
    local n = 0
    for _, cont in ipairs(I.PLAYER_CONTAINERS) do
        for _, it in ipairs(I.Get(p, cont)) do
            local info = I.Info(it.id, it.c)
            if info.isBox and info.ammo and string.lower(info.ammo) == string.lower(AMMO) then n = n + (it.r or 0) end
        end
    end
    return n
end

local function live(class)
    local n = 0
    for _, e in ipairs(ents.FindByClass(class)) do if not e:IsMarkedForDeletion() then n = n + 1 end end
    return n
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

-- out of its slot into the pockets, then (the next step) back, as the inventory window's two moves
-- do (handlers UNEQUIP and EQUIP, sv_containers.lua). `hand`: another weapon in hand meanwhile, so
-- the new copy is drawn later, not inside Give. -> what went wrong, or nil
local function out(p, cat, hand)
    local item = I.TakeOff(p, cat)
    if not item then return "nothing taken off" end
    table.insert(I.Get(p, "Uniform"), item)
    if hand then
        if not p:HasWeapon("weapon_crowbar") then p:Give("weapon_crowbar") end
        p:SelectWeapon("weapon_crowbar")
    end
end

local function back(p, class)
    local list = I.Get(p, "Uniform")
    for k, it in ipairs(list) do
        if it.id == I.GENERIC_WEAPON and it.c == class then
            table.remove(list, k)
            local ok, why = I.Equip(p, it)
            if not ok then return "refused: " .. tostring(why) end
            p:SelectWeapon(class)
            return
        end
    end
    return "not in the pockets"
end

local function cases()
    local list = {}
    for _, class in ipairs(GUNS) do
        for _, withBoxes in ipairs({ false, true }) do
            list[#list + 1] = {
                name = class .. (withBoxes and ", rounds in boxes" or ", no box of its munition") .. ": 6 trips out of the slot and back make no munition",
                async = true,
                timeout = 25,
                func = function()
                    local p = testBot("ais_bot1")
                    reset(p)
                    local cat = I.Info(I.GENERIC_WEAPON, class).cat
                    local base = {}
                    steps({
                        function() end, -- (the reset's StripAmmo guards the reserve for 2 ticks)
                        function()
                            if withBoxes then I.GiveRounds(p, AMMO, 45) I.SyncAmmo(p) end
                            local ok = I.Equip(p, { id = I.GENERIC_WEAPON, c = class, r = 7 })
                            expect(ok).to.beTrue()
                            p:SelectWeapon(class)
                        end,
                        function()
                            I.SyncAmmo(p)
                            base.reserve, base.boxes = p:GetAmmoCount(AMMO), boxes(p)
                            expect(base.reserve).to.equal(withBoxes and 45 or 0)
                            expect(base.boxes).to.equal(withBoxes and 45 or 0)
                            expect(p:GetWeapon(class):Clip1()).to.equal(7)
                        end,
                        function() expect(out(p, cat, false)).to.beNil() end,
                        function() expect(back(p, class)).to.beNil() end,
                        function() expect(out(p, cat, true)).to.beNil() end,
                        function() expect(back(p, class)).to.beNil() end,
                        function() expect(out(p, cat, false)).to.beNil() end,
                        function() expect(back(p, class)).to.beNil() end,
                        function() expect(out(p, cat, true)).to.beNil() end,
                        function() expect(back(p, class)).to.beNil() end,
                        function() expect(out(p, cat, false)).to.beNil() end,
                        function() expect(back(p, class)).to.beNil() end,
                        function() expect(out(p, cat, true)).to.beNil() end,
                        function() expect(back(p, class)).to.beNil() end,
                    }, 0.6, function()
                        expect(p:GetActiveWeapon():GetClass()).to.equal(class)
                        expect(p:GetAmmoCount(AMMO)).to.equal(base.reserve)
                        I.SyncAmmo(p)
                        expect(p:GetAmmoCount(AMMO)).to.equal(base.reserve)
                        expect(boxes(p)).to.equal(base.boxes)
                        expect(p:GetWeapon(class):Clip1()).to.equal(7)
                        expect(live(class)).to.equal(1)
                        reset(p)
                        done()
                    end)
                end,
            }
        end
        -- control: a copy given by code keeps its base's gift (the imitation does give it)
        list[#list + 1] = {
            name = class .. ": a copy given by code keeps its base's gift",
            async = true,
            timeout = 10,
            func = function()
                local p = testBot("ais_bot1")
                reset(p)
                steps({
                    function() end,
                    function() p:Give(class) p:SelectWeapon(class) end,
                }, 0.7, function()
                    expect(p:GetAmmoCount(AMMO)).to.equal(CAP * 3)
                    reset(p)
                    done()
                end)
            end,
        }
    end
    return list
end

return {
    groupName = "AIS first copy munition",
    afterAll = function()
        for _, p in ipairs(player.GetBots()) do
            if p:Nick() == "ais_bot1" then reset(p) end
        end
    end,
    cases = cases(),
}
