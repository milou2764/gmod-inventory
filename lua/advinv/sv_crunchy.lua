--[[
    Crunchy's Ultimate Item Pickups (Workshop 2690914262), server side (shared: sh_crunchy.lua).
    Its ammunition piles, universal cases and resupply crates hand rounds out with GiveAmmo / SetAmmo
    when used or touched, and say nothing of their type or number beforehand: those rounds become ammo
    boxes (AdvInv.GainsToBoxes), else the next sync took them away again from a player who keeps boxes
    of that ammunition. Its entities that are items (sh_crunchy_data.lua) are left as they are.
--]]
local I = AdvInv

-- (wrapped once: the function in place is our wrapper. A class registered again, a Lua refresh of the
-- addon, puts its plain function back: wrapped again)
local function wrap(t, name)
    local f = rawget(t, name)
    if not isfunction(f) or rawget(t, "AdvInvCrunchyW" .. name) == f then return end
    t["AdvInvCrunchy" .. name] = f
    local w = function(self, a, b, ...)
        local ply = IsValid(a) and a:IsPlayer() and a or nil
        if not ply and name == "Use" and IsValid(b) and b:IsPlayer() then ply = b end
        if not ply then return f(self, a, b, ...) end
        return I.GainsToBoxesOf(self, ply, f, self, a, b, ...)
    end
    t[name] = w
    t["AdvInvCrunchyW" .. name] = w
end

local NAMES = { "Use", "Touch", "StartTouch" }
local wrapped = {} -- classes whose functions are wrapped

-- An entity made before its class was wrapped (placed by the map, brought back by a persistence addon)
-- keeps the functions it was made with: wrapped one by one.
local function wrapEntity(ent)
    if not (IsValid(ent) and wrapped[ent:GetClass()]) then return end
    local t = ent:GetTable()
    for _, name in ipairs(NAMES) do wrap(t, name) end
end

local function register()
    if not I.CrunchyActive then return end
    for class, t in pairs(scripted_ents.GetList()) do
        local e = istable(t) and t.t
        if istable(e) and e.Category == I.CRUNCHY_CATEGORY and not I.CrunchyItems[class] then
            for _, name in ipairs(NAMES) do wrap(e, name) end
            wrapped[class] = true
        end
    end
    for class in pairs(wrapped) do
        for _, ent in ipairs(ents.FindByClass(class)) do wrapEntity(ent) end
    end
end
I.CrunchyRegister = register
hook.Add("OnEntityCreated", "AdvInv_CrunchyAmmo", function(ent)
    if next(wrapped) == nil then return end
    timer.Simple(0, function() wrapEntity(ent) end) -- (its table is filled after this hook)
end)
-- (after sh_crunchy.lua's Initialize hook: hooks run in no fixed order, so on the next tick)
hook.Add("Initialize", "AdvInv_CrunchyAmmo", function() timer.Simple(0, register) end)
hook.Add("AdvInv_RegisterItems", "AdvInv_CrunchyAmmo", register)
