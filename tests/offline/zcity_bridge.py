"""Offline checks of the Z-City bridge (lua/advinv/sh_zcity.lua, sv_zcity.lua) with lupa.

The bridge's files are the real ones. AIS's slot functions are small stand-ins that do what the real
ones do (sv_containers.lua I.Equip / I.TakeOff, sv_death.lua I.MakeBody / I.BodyClear, sv_inventory.lua
PlayerDroppedWeapon / I.WeaponFellAtDeath). Z-City's armour and death code is written again here from
reading it (homigrad/sv_equipment.lua, sv_inventory.lua, fake/sv_tier_0.lua, entities/armor_base):
Workshop Lua is never run. Each death is played in both hook orders (GMod's hook order is not fixed).
"""
import sys
from pathlib import Path

import lupa

ROOT = Path(__file__).resolve().parents[2] / "lua" / "advinv"
L = lupa.LuaRuntime(unpack_returned_tuples=True)

L.execute(r"""
unpack = unpack or table.unpack
SERVER, CLIENT = true, false
FCVAR_ARCHIVE, FCVAR_NOTIFY, FCVAR_REPLICATED = 1, 2, 4
CVARS = { advinv_death_drop = 3, advinv_zcity_round_reset = 1 }
function CreateConVar(name, def) CVARS[name] = CVARS[name] or tonumber(def) return GetConVar(name) end
function GetConVar(name)
    return { GetInt = function() return CVARS[name] end, GetBool = function() return CVARS[name] ~= 0 end }
end
function istable(x) return type(x) == "table" end
function isstring(x) return type(x) == "string" end
function isnumber(x) return type(x) == "number" end
function isfunction(x) return type(x) == "function" end
function isvector(x) return type(x) == "table" and x.isvec end
function isangle(x) return type(x) == "table" and x.isang end
function isentity(x) return type(x) == "table" and x.isent end
function Vector(x, y, z) return { isvec = true, x, y, z } end
function Angle(p, y, r) return { isang = true, p, y, r } end
function IsValid(x) return type(x) == "table" and not x.removed end
function ErrorNoHalt(m) ERRORS[#ERRORS + 1] = m end
ERRORS = {}
function string.Replace(s, a, b) local i, j = string.find(s, a, 1, true) if not i then return s end return s:sub(1, i - 1) .. b .. s:sub(j + 1) end
function table.HasValue(t, v) for _, x in pairs(t) do if x == v then return true end end return false end
function table.RemoveByValue(t, v) for k, x in pairs(t) do if x == v then t[k] = nil return k end end end
function table.Copy(t, seen) -- (as GMod's: tables met again are not copied twice)
    seen = seen or {}
    if seen[t] then return seen[t] end
    local o = {}
    seen[t] = o
    for k, v in pairs(t) do o[k] = type(v) == "table" and table.Copy(v, seen) or v end
    return setmetatable(o, getmetatable(t))
end
local function ser(v)
    if type(v) == "table" then
        local p = {}
        for k, x in pairs(v) do p[#p + 1] = "[" .. ser(k) .. "]=" .. ser(x) end
        return "{" .. table.concat(p, ",") .. "}"
    end
    return type(v) == "string" and string.format("%q", v) or tostring(v)
end
util = {
    TableToJSON = function(t) return ser(t) end,
    JSONToTable = function(s) local f = load("return " .. s) return f and f() end,
}
TICK = 1
engine = { TickCount = function() return TICK end, ActiveGamemode = function() return "zcity" end }
TIMERS = {}
REPEAT = {}
timer = { Simple = function(_, f) TIMERS[#TIMERS + 1] = f end, Create = function(n, _, _, f) REPEAT[n] = f end }
function nextTick() TICK = TICK + 1 local t = TIMERS TIMERS = {} for _, f in ipairs(t) do f() end end
-- hooks: run in the order of ORDER[event] when given, else as added (GMod: no fixed order)
HOOKS, ORDER = {}, {}
hook = {
    GetTable = function() return HOOKS end,
    Add = function(ev, name, f) HOOKS[ev] = HOOKS[ev] or {} HOOKS[ev][name] = f
        HOOKNAMES = HOOKNAMES or {} HOOKNAMES[ev] = HOOKNAMES[ev] or {}
        if not table.HasValue(HOOKNAMES[ev], name) then table.insert(HOOKNAMES[ev], name) end end,
    Run = function(ev, ...)
        local names = ORDER[ev] or (HOOKNAMES and HOOKNAMES[ev]) or {}
        for _, n in ipairs(names) do
            local f = HOOKS[ev] and HOOKS[ev][n]
            if f then local a, b, c = f(...) if a ~= nil then return a, b, c end end
        end
    end,
}
-- (STORED: the inventory's items; ZCENTS: Z-City's entity classes, as scripted_ents keeps them)
ZCENTS = {}
scripted_ents = { STORED = {}, Register = function(t, c) scripted_ents.STORED[c] = t end,
    GetList = function() return ZCENTS end,
    GetStored = function(c) return ZCENTS[c] or (scripted_ents.STORED[c] and { t = scripted_ents.STORED[c] }) end,
    IsBasedOn = function(c, base)
        local e = ZCENTS[c]
        while e do
            if e.t.Base == base then return true end
            e = ZCENTS[e.t.Base]
        end
        return false
    end }
language = { GetPhrase = function(k) return k end }
SPAWNED = {}
function player_GetAll() return PLAYERS end
player = { GetAll = function() return PLAYERS end }
PLAYERS = {}

-- entities
local Ent = {}
Ent.__index = Ent
ENTS_BY_IDX, NEXTIDX = {}, 100
function newEnt(kind)
    NEXTIDX = NEXTIDX + 1
    local e = setmetatable({ isent = true, kind = kind, nw = {}, nw2 = {}, netvar = {}, idx = NEXTIDX }, Ent)
    ENTS_BY_IDX[NEXTIDX] = e
    return e
end
function Entity(i) return ENTS_BY_IDX[i] end
function SafeRemoveEntity(e) if e then e.removed = true end end
-- ents.Create: a Z-City entity gets its class's functions and its bases' (as scripted_ents.Get, when made)
ents = { Create = function(class)
    local e = newEnt("equip")
    e.class = class
    local chain, c = {}, class
    while ZCENTS[c] do table.insert(chain, 1, ZCENTS[c].t) c = ZCENTS[c].t.Base end
    for _, t in ipairs(chain) do for k, v in pairs(t) do e[k] = type(v) == "table" and table.Copy(v) or v end end
    return e
end }
function Ent:IsPlayer() return self.kind == "player" end
function Ent:IsRagdoll() return self.kind == "ragdoll" end
function Ent:Alive() return self.alive end
function Ent:GetNW2Int(k, d) return self.nw2[k] or d or 1 end
function Ent:SetNW2Int(k, v) self.nw2[k] = v end
function Ent:GetNWInt(k, d) local v = self.nw[k] if v == nil then return d or 0 end return v end
function Ent:SetNWInt(k, v) self.nw[k] = v end
function Ent:GetNWString(k, d) local v = self.nw[k] if v == nil then return d or "" end return v end
function Ent:SetNWString(k, v) self.nw[k] = v end
function Ent:GetNWEntity(k) return self.nw[k] end
function Ent:SetNWEntity(k, v) self.nw[k] = v end
function Ent:SetNWBool(k, v) self.nw[k] = v end
function Ent:GetNetVar(k, d) local v = self.netvar[k] if v == nil then return d end return v end
function Ent:SetNetVar(k, v) self.netvar[k] = v end
function Ent:Remove() self.removed = true end
function Ent:IsMarkedForDeletion() return self.removed end
function Ent:GetClass() return self.class end
function Ent:GetOwner() return self.owner end
function Ent:UserID() return 1 end
function Ent:EntIndex() return self.idx end
function Ent:Spawn() end
function Ent:SetPos() end
function Ent:SteamID() return self.sid or "STEAM_0:0:1" end
function Ent:GetPos() return Vector(0, 0, 0) end
-- Z-City's Entity:SyncArmor (sh_armorstuff.lua)
function Ent:SyncArmor()
    if self.armors then
        self:SetNetVar("Armor", self.armors)
        local rag = self.FakeRagdoll
        if IsValid(rag) then rag:SetNetVar("Armor", self.armors) end
    end
end
-- weapons
function Ent:GetActiveWeapon() return self.active end
function Ent:SetActiveWeapon(w) self.active = w end
function Ent:GetWeapon(c) for _, w in ipairs(self.weps) do if w.class == c then return w end end end
function Ent:GetWeapons() return self.weps end
function Ent:Give(c) local w = newEnt("weapon") w.class = c w.owner = self table.insert(self.weps, w) return w end
local function detach(p, w) for i, x in ipairs(p.weps) do if x == w then table.remove(p.weps, i) end end if p.active == w then p.active = nil end end
function Ent:DropWeapon(w)
    detach(self, w) w.owner = nil
    hook.Run("PlayerDroppedWeapon", self, w)
end
function Ent:StripWeapon(c)
    local w = self:GetWeapon(c) if not w then return end
    self:DropWeapon(w) w.removed = true -- (GMod drops it, then deletes it)
end
function Ent:GetAmmo() return table.Copy(self.ammo) end
function newPlayer()
    local p = newEnt("player")
    p.alive, p.weps, p.ammo, p.armors, p.pockets = true, {}, {}, {}, {}
    p.AdvInvSlotExtra = {}
    PLAYERS[#PLAYERS + 1] = p
    return p
end
game = { GetAmmoName = function(id) return ({ [1] = "9x19 mm Parabellum", [2] = "Pistol" })[id] end }

---------------------------------------------------------------- AIS stand-ins (as the real ones)
AdvInv = {}
local I = AdvInv
I.GearCat = { NVGs = true, Helmet = true, Gasmask = true, Rucksack = true, Vest = true, Radio = true, Uniform = true }
I.WeaponCat = { "PrimaryWep", "SecondaryWep", "RocketLauncher" }
I.Items, I.IDClass, I.ClassID = {}, {}, {}
I.WeaponDataAdapters = {}
function I.T(en) return en end
function I.L(k, a) return k .. ":" .. tostring(a) end
TOLD = {}
function I.Tell(ply, m) TOLD[#TOLD + 1] = m end
DEF = {} -- id -> { cat, weaponClass, ent table }
function I.Info(id) local d = DEF[id] or {} return { cat = d.cat, name = d.name or "?", weaponClass = d.weaponClass, isBox = d.ammo ~= nil, ammo = d.ammo } end
function defineItem(class, cat, weaponClass, ent)
    local id = 100 + #I.IDClass + 1
    while I.IDClass[id] do id = id + 1 end
    I.IDClass[id], I.ClassID[class] = class, id
    DEF[id] = { cat = cat, weaponClass = weaponClass, ent = ent or {}, name = class }
    return id
end
local function isWeaponCat(cat) return table.HasValue(I.WeaponCat, cat) end
function I.SlotID(ply, cat) return isWeaponCat(cat) and (ply.nw[cat] or 1) or ply:GetNW2Int(cat) end
function I.SlotInfo(ply, cat)
    local id = I.SlotID(ply, cat)
    return id > 1 and I.Info(id) or {}
end
function I.SlotOfWeaponClass(ply, class)
    for _, cat in ipairs(I.WeaponCat) do if I.SlotInfo(ply, cat).weaponClass == class then return cat end end
end
function I.Equip(ply, item)
    local d = DEF[item.id]
    if not d then return false end
    local cat = d.cat
    if I.SlotID(ply, cat) > 1 then return false end
    if isWeaponCat(cat) then
        local w = ply:GetWeapon(d.weaponClass) or ply:Give(d.weaponClass)
        ply.nw[cat], ply.nw[cat .. "Rounds"] = item.id, item.r or 0
        ply.AdvInvSlotExtra[cat] = item.x
        return true
    end
    local t = d.ent
    if t.CanBeEquipped and not t:CanBeEquipped(ply) then return false end
    ply:SetNW2Int(cat, item.id)
    ply.AdvInvSlotExtra[cat] = item.x
    hook.Run("AdvInv_GearEquipped", ply, cat, item)
    return true
end
function I.TakeOff(ply, cat)
    local id = I.SlotID(ply, cat)
    if id <= 1 then return end
    local item = { id = id, r = 0, a = 0 }
    if isWeaponCat(cat) then
        local d = DEF[id]
        local w = ply:GetWeapon(d.weaponClass)
        item.r = w and 30 or ply:GetNWInt(cat .. "Rounds")
        item.x = ply.AdvInvSlotExtra[cat]
        if w then ply:StripWeapon(d.weaponClass) end
        ply.nw[cat] = 1
        return item
    end
    item.x = ply.AdvInvSlotExtra[cat]
    hook.Run("AdvInv_GearTakenOff", ply, cat, item)
    ply.AdvInvSlotExtra[cat] = nil
    ply:SetNW2Int(cat, 1)
    return item, nil
end
function I.Store(ply, item) table.insert(ply.pockets, item) return true end
-- saved inventories (sv_inventory.lua I.Save / I.Record / I.Load, sv_database.lua), in memory
I.TABLE = "advinv_inventory"
RECORDS = {}
I.PLAYER_CONTAINERS = { "Uniform" }
function I.Get(ply, cont) return cont == "Uniform" and ply.pockets or {} end
function I.GetOwnerID() return OWNER_ID end
function I.Save(ply, owner)
    local r = { slots = {}, pockets = table.Copy(ply.pockets) }
    for cat in pairs(I.GearCat) do if ply:GetNW2Int(cat) > 1 then r.slots[cat] = { id = ply:GetNW2Int(cat), x = ply.AdvInvSlotExtra[cat] } end end
    for _, cat in ipairs(I.WeaponCat) do if I.SlotID(ply, cat) > 1 then r.slots[cat] = { id = I.SlotID(ply, cat), r = 30 } end end
    RECORDS[owner] = r
end
function I.Record(owner) return RECORDS[owner] end
function I.Load(ply, owner)
    local r = RECORDS[owner]
    if not r then return end
    for cat, it in pairs(r.slots) do I.Equip(ply, table.Copy(it)) end
    ply.pockets = table.Copy(r.pockets)
end
function SQLStr(v) return "'" .. tostring(v) .. "'" end
function I.SQLRequest(q)
    local pat = string.match(q, "LIKE '([^']*)'")
    if string.find(q, "DELETE", 1, true) and pat then
        local prefix = string.gsub(pat, "%%$", "")
        for k in pairs(RECORDS) do if string.find(k, prefix, 1, true) == 1 then RECORDS[k] = nil end end
    end
end
function I.Clear(ply)
    for _, cat in ipairs(I.WeaponCat) do if I.SlotID(ply, cat) > 1 then I.TakeOff(ply, cat) end end
    hook.Run("AdvInv_SlotsReset", ply)
    for cat in pairs(I.GearCat) do ply:SetNW2Int(cat, 1) ply.AdvInvSlotExtra[cat] = nil end
    ply.pockets = {}
end
function I.SpawnItem(item) table.insert(SPAWNED, item) end
function I.DropPos() return Vector(0, 0, 0) end
function I.ReleaseSlot(ply, cat) ply.nw[cat] = 1 ply.AdvInvSlotExtra[cat] = nil end
function I.IsBody(ent) return IsValid(ent) and ent.nw.AdvInvBody == true end
function I.CarryConfig() return nil end
function I.SlotRef(ply, cat) return I.SlotID(ply, cat) end
function I.GiveWeapons() end
function I.ItemFromEntity(w) return w and w.isent and w.kind == "weapon" and { id = I.ClassID["w_" .. w.class] } or nil end
function I.Use(ply, w) local it = I.ItemFromEntity(w) if it and it.id then I.Store(ply, it) w.removed = true end end
-- sv_death.lua
function I.BodyClear(body, cat)
    local item = body.AdvInvSlots[cat]
    body.AdvInvSlots[cat] = nil
    if item then hook.Run("AdvInv_BodySlotCleared", body, cat, item) end
    body:SetNW2Int(cat, 1)
end
function I.MakeBody(ply, _, rag)
    local body = IsValid(rag) and rag or newEnt("ragdoll")
    body:SetNWBool("AdvInvBody", true)
    body.AdvInvSlots = {}
    local held = ply:GetActiveWeapon()
    held = IsValid(held) and held:GetClass() or nil
    local mode = CVARS.advinv_death_drop -- (as transfer(): 2 the weapons too, 3 the worn gear too)
    for _, cat in ipairs(mode >= 2 and I.WeaponCat or {}) do
        local id = I.SlotID(ply, cat)
        if id > 1 then
            local wasHeld = held and I.Info(id).weaponClass == held
            local item = I.TakeOff(ply, cat)
            if wasHeld then I.SpawnItem(item) else body.AdvInvSlots[cat] = item end
        end
    end
    for cat in pairs(mode >= 3 and I.GearCat or {}) do
        if I.SlotID(ply, cat) > 1 then
            local item = I.TakeOff(ply, cat)
            body.AdvInvSlots[cat] = item
            body:SetNW2Int(cat, item.id)
        end
    end
    body.AdvInvPockets = ply.pockets
    ply.pockets = {}
    return body
end
-- sv_inventory.lua: PlayerDroppedWeapon (its tags) and I.WeaponFellAtDeath, as written there
hook.Add("PlayerDroppedWeapon", "AdvInv_KeepRounds", function(ply, wep)
    local cat = I.SlotOfWeaponClass(ply, wep:GetClass())
    if not cat then return end
    wep.AdvInvDroppedBy = ply
    ply.AdvInvFell = ply.AdvInvFell or {}
    ply.AdvInvFell[cat] = { wep = wep, tick = engine.TickCount(), mode = 0 }
end)
function I.WeaponFellAtDeath(ply, cat, keep)
    local f = ply.AdvInvFell and ply.AdvInvFell[cat]
    local wep = f and f.wep
    if not (f and f.tick == engine.TickCount() and IsValid(wep)) then return false end
    if IsValid(wep:GetOwner()) or wep:IsMarkedForDeletion() then return false end
    if I.SlotOfWeaponClass(ply, wep:GetClass()) ~= cat then return false end
    if keep then wep:Remove() return true end
    I.ReleaseSlot(ply, cat)
    return true
end

---------------------------------------------------------------- Z-City, written again from its code
hg = {}
-- Z-City's coop save (gamemodes/zcity/gamemode/modes/coop/sv_cooppersistence.lua), written again
hg.CoopPersistence = { PendingSave = {}, LoadedData = {} }
function hg.CoopPersistence.SavePlayerData(ply)
    local d = { Weapons = {}, Ammo = {}, Armor = table.Copy(ply.armors) }
    for _, w in ipairs(ply.weps) do d.Weapons[w.class] = true end
    for id, n in pairs(ply.ammo) do d.Ammo[game.GetAmmoName(id)] = n end
    hg.CoopPersistence.PendingSave[ply:SteamID()] = d
end
function hg.CoopPersistence.RestorePlayerData(ply)
    local d = hg.CoopPersistence.LoadedData[ply:SteamID()]
    if not d then return false end
    for class in pairs(d.Weapons) do ply:Give(class) end
    for name, n in pairs(d.Ammo) do GIVEN_AMMO[name] = (GIVEN_AMMO[name] or 0) + n end
    for _, key in pairs(d.Armor) do hg.AddArmor(ply, key) end
    return true, d
end
function hg.CoopPersistence.ClearSavedData() hg.CoopPersistence.PendingSave, hg.CoopPersistence.LoadedData = {}, {} end
GIVEN_AMMO = {}
-- Z-City's newer equipment, written again (entities/ent_zcity_equipment_base.lua)
ZC_ARMOR_SLOT_HEAD, ZC_ARMOR_SLOT_FACE, ZC_ARMOR_SLOT_EYES, ZC_ARMOR_SLOT_EARS = 4, 5, 6, 7
ZC_ARMOR_SLOT_TORSO, ZC_ARMOR_SLOT_BELLY = 8, 13
local EQB = { Base = "base_anim" }
function EQB:CanWear(user)
    for _, i in ipairs(user:GetNetVar("zc_equipment", {})) do
        local o = Entity(i)
        if o and not o.removed then for slot in pairs(o.SlotOccupation) do if self.SlotOccupation[slot] then return false, o end end end
    end
    return true
end
function EQB:Use(user)
    local ok, other = self:CanWear(user)
    if not ok then other:Unwear(user) return end
    self:Wear(user)
end
function EQB:Wear(user, keepLook, noChange)
    if not self.Respawned then
        local e = ents.Create(self.class) e.Respawned = true e:Spawn() e:Wear(user, keepLook, noChange)
        SafeRemoveEntity(self) return
    end
    if not noChange then local l = user:GetNetVar("zc_equipment", {}) l[#l + 1] = self:EntIndex() user:SetNetVar("zc_equipment", l) end
    self.parent, self.WearOwner = user, user
end
function EQB:Unwear(user, keepLook, noChange)
    if not noChange then local l = user:GetNetVar("zc_equipment", {}) table.RemoveByValue(l, self:EntIndex()) user:SetNetVar("zc_equipment", l) end
    self.parent, self.WearOwner = nil, nil
end
ZCENTS.ent_zcity_equipment_base = { t = EQB }
ZCENTS.ent_zcity_armor_base = { t = { Base = "ent_zcity_equipment_base", SlotOccupation = {} } }
ZCENTS.ent_new_armor_vest9 = { t = { Base = "ent_zcity_armor_base", PrintName = "Test vest", Model = "models/v.mdl",
    SlotOccupation = { [8] = true, [13] = true }, Male = { Model = "models/v_on.mdl", BoneMerge = true },
    Durability = 100, PlatesLinks = { Front = "FrontPlate" }, FrontPlate = { Durability = 170 } } }
ZCENTS.ent_new_armor_helmet9 = { t = { Base = "ent_zcity_armor_base", PrintName = "Test helmet", Model = "models/h.mdl",
    SlotOccupation = { [4] = true, [6] = true }, Male = { Model = "models/h.mdl", ParentBone = "ValveBiped.Bip01_Head1" } } }
ZCENTS.ent_new_nvg9 = { t = { Base = "ent_zcity_armor_base", PrintName = "Test NVG", Model = "models/n.mdl",
    SlotOccupation = { [6] = true }, Male = { Model = "models/n.mdl" } } }
hook.Add("ItemsTransfered", "TransferEquipment", function(ply, ragdoll)
    local l = ply:GetNetVar("zc_equipment", {})
    if #l < 1 then return end
    for i = 1, #l do local e = Entity(l[i]) if e and not e.removed then e:Unwear(ply, true, true) e:Wear(ragdoll, true, true) end end
    ragdoll:SetNetVar("zc_equipment", l)
    ply:SetNetVar("zc_equipment", {})
end)
local function piece(plc, mdl, extra)
    local t = { plc, mdl, Vector(1, 2, 3), Angle(0, 90, 90), bone = "ValveBiped.Bip01_Spine2", model = mdl,
        material = { "mat/" .. plc .. "_a", "mat/" .. plc .. "_b" } }
    for k, v in pairs(extra or {}) do t[k] = v end
    return t
end
hg.armor = {
    torso = { vest1 = piece("torso", "models/vest1.mdl", { nobonemerge = true }), vest2 = piece("torso", "models/vest2_prop.mdl", { model = "models/vest2_on.mdl" }),
              cmb_armor = piece("torso", "models/cmb.mdl", { nodrop = true }) },
    head = { helmet1 = piece("head", "models/helmet1.mdl"), helmet9 = piece("head", "models/full.mdl", { restricted = { "face" } }) },
    face = { mask1 = piece("face", "models/mask1.mdl", { voice_change = true }), nightvision1 = piece("face", "models/nvg.mdl", { NVGRender = function() end }) },
    ears = { headphones1 = piece("ears", "models/headset.mdl") },
}
local function placementOf(key) for plc, t in pairs(hg.armor) do if t[key] then return plc end end end
function hg.CanEquipArmorPiece() return true end
function hg.AddArmor(ply, equipment, ent)
    if hook.Run("CanEquipArmor", ply, equipment) == false then return nil end
    if istable(equipment) then for _, e in pairs(equipment) do hg.AddArmor(ply, e) end return end
    equipment = string.Replace(equipment, "ent_armor_", "")
    local placement = placementOf(equipment)
    if not placement then return false end
    for plc, arm in pairs(table.Copy(ply.armors)) do
        local r = hg.armor[plc][arm].restricted
        if r and table.HasValue(r, placement) then if not hg.DropArmor(ply, ply.armors[plc]) then return false end end
        local r2 = hg.armor[placement][equipment].restricted
        if r2 and table.HasValue(r2, plc) then if not hg.DropArmor(ply, ply.armors[plc]) then return false end end
    end
    if ply.armors[placement] and ply:IsPlayer() then
        if not hg.DropArmor(ply, ply.armors[placement]) then return false end
    end
    if ent then ply:SetNWString("ArmorMaterials" .. equipment, ent.mat)
    else ply:SetNWString("ArmorMaterials" .. equipment, hg.armor[placement][equipment].material[1]) end
    ply.armors[placement] = equipment
    ply:SyncArmor()
    return true
end
local function spawnArmor(key, from)
    local e = newEnt("armor") e.class = "ent_armor_" .. key e.mat = from:GetNWString("ArmorMaterials" .. key)
    SPAWNED[#SPAWNED + 1] = e return e
end
function hg.DropArmorForce(ent, equipment)
    if not table.HasValue(ent.armors, equipment) then return false end
    local e = spawnArmor(equipment, ent)
    table.RemoveByValue(ent.armors, equipment)
    ent:SyncArmor()
    return e
end
function hg.DropArmor(ply, equipment)
    if not table.HasValue(ply.armors, equipment) then return false end
    local plc = placementOf(equipment)
    if hg.armor[plc][equipment].nodrop then return false end
    spawnArmor(equipment, ply)
    table.RemoveByValue(ply.armors, equipment)
    ply:SyncArmor()
    return true
end
-- an armour entity used (armor_base ENT:TakeByPlayer)
function useArmorEntity(ply, e)
    if hg.AddArmor(ply, string.sub(e.class, 11), e) then e.removed = true return true end
end
-- its loot menu taking a piece (sv_inventory.lua TakeItem.Armor)
function lootArmor(ply, ent, placement)
    local armor = ent.armors and ent.armors[placement]
    if not armor or (ply.armors and ply.armors[placement]) then return end
    if not hg.AddArmor(ply, armor) then return end
    ent.armors[placement] = nil
    hook.Run("ItemTransfer", ply, ent, placement, armor)
    ent:SyncArmor()
end
hook.Add("ItemTransfer", "TransferMats", function(ply, ent, placement, armor)
    ply:SetNWString("ArmorMaterials" .. armor, ent:GetNWString("ArmorMaterials" .. armor)) ent:SetNWString("ArmorMaterials" .. armor, nil)
end)
hook.Add("ItemsTransfered", "TransferMats", function(ply, ragdoll)
    for _, v in pairs(ply:GetNetVar("Armor", {})) do
        ragdoll:SetNWString("ArmorMaterials" .. v, ply:GetNWString("ArmorMaterials" .. v)) ply:SetNWString("ArmorMaterials" .. v, nil)
    end
end)
-- death (sv_inventory.lua, fake/sv_tier_0.lua)
hook.Add("PlayerDropWeapon", "homigrad-inventory", function(ply)
    local wep = ply:GetActiveWeapon()
    if not IsValid(wep) then return end
    ply:DropWeapon(wep)
    ply:SetActiveWeapon(nil)
end)
ZC_DEATH = {
    Fake = function(ply) local r = newEnt("ragdoll") ply:SetNWEntity("RagdollDeath", r) ply.RagdollDeath = r end,
    inv = function(ply) hook.Run("PlayerDropWeapon", ply) end,
    post = function(ply)
        local rag = ply:GetNWEntity("RagdollDeath")
        local inv = { Weapons = {}, Ammo = ply:GetAmmo() }
        for _, w in ipairs({ unpack(ply.weps) }) do ply:DropWeapon(w) inv.Weapons[w.class] = w end
        ply:SetNetVar("Inventory", inv)
        if IsValid(rag) then
            rag.inventory = ply:GetNetVar("Inventory", {})
            hook.Run("ItemsTransfered", ply, rag)
            rag:SetNetVar("Armor", ply.armors)
            rag.armors = rag:GetNetVar("Armor", {})
            ply:SetNetVar("Armor", {})
            ply.armors = {}
        end
    end,
}
""")

for f in ["sh_zcity.lua", "sv_zcity.lua"]:
    L.execute((ROOT / f).read_text(encoding="utf-8"))

L.execute(r"""
local I = AdvInv
FAILS = {}
function check(cond, msg) if not cond then FAILS[#FAILS + 1] = msg end end
-- Z-City's pickup hook taking a looted weapon as an ordinary one (sh_weaponsinv.lua, when its slot is full)
hook.Add("PlayerCanPickupWeapon", "homigrad-weapons", function(ply, wep) if wep.IsSpawned == false then ZC_TOOK = true return true end end)
hook.Add("PlayerCanPickupWeapon", "AdvInv_WorldWeapons", function(ply, wep) if I.ZCityLootTake(ply, wep) then return false end end)
hook.Run("Initialize")
hook.Run("InitPostEntity")
nextTick()
-- the items the bridge registered, numbered as AdvInv_InitItems would
for class, t in pairs(scripted_ents.STORED) do defineItem(class, t.AdvInvCategory, nil, t) end
defineItem("jmod_vest", "Vest")
defineItem("w_weapon_ak", "PrimaryWep", "weapon_ak")
defineItem("w_weapon_glock", "SecondaryWep", "weapon_glock")
DEF[defineItem("box_9mm", nil)].ammo = "9x19 mm Parabellum"
local ZC = I.ZC
local function id(key) return I.ClassID[ZC.ByKey[key]] end
check(ZC.ByKey.vest1 and ZC.ByKey.helmet1 and ZC.ByKey.mask1, "pieces registered")
check(ZC.ByKey.cmb_armor == nil, "class piece (nodrop) not an item")
check(scripted_ents.STORED[ZC.ByKey.nightvision1].AdvInvCategory == "NVGs", "night vision in the NVG slot")
check(scripted_ents.STORED[ZC.ByKey.headphones1].AdvInvCategory == "Radio", "headphones in the radio slot")
check(scripted_ents.STORED[ZC.ByKey.vest2].Attach == nil, "rigged worn model bonemerged")
check(scripted_ents.STORED[ZC.ByKey.vest1].Attach ~= nil, "nobonemerge piece placed by its offset")
check(hg.AddArmor == hg.AdvInvAddArmor, "AddArmor wrapped")

-- 1. through the inventory: Z-City wears it with the item's material; taken off: off Z-City, state kept
local p = newPlayer()
check(I.Equip(p, { id = id("vest1"), x = util.TableToJSON({ m = "mat/torso_b" }) }), "equip vest1")
check(p.armors.torso == "vest1", "1: Z-City wears vest1")
check(p:GetNWString("ArmorMaterialsvest1") == "mat/torso_b", "1: item's material applied")
local it = I.TakeOff(p, "Vest")
check(p.armors.torso == nil, "1: off Z-City")
check(util.JSONToTable(it.x).m == "mat/torso_b", "1: material kept in the item")

-- 2. Z-City's entity used: the item goes into its slot; a JMod vest there makes room (stored)
local p = newPlayer()
I.Equip(p, { id = I.ClassID.jmod_vest })
local e = newEnt("armor") e.class = "ent_armor_vest2" e.mat = "mat/torso_b"
check(useArmorEntity(p, e), "2: entity used")
check(p:GetNW2Int("Vest") == id("vest2"), "2: adopted into the vest slot")
check(#p.pockets == 1 and p.pockets[1].id == I.ClassID.jmod_vest, "2: the JMod vest stored")
nextTick()
check(util.JSONToTable(p.AdvInvSlotExtra.Vest or "{}").m == "mat/torso_b", "2: the entity's material kept")

-- 3. Z-City drops it (its menu): its entity is the item, the slot is freed (no second copy)
local before = #SPAWNED
check(hg.DropArmor(p, "vest2"), "3: dropped")
check(p:GetNW2Int("Vest") == 1, "3: slot freed")
check(#SPAWNED == before + 1, "3: one entity, nothing more")

-- 4. a loadout's vest by name while the slot holds another Z-City vest: Z-City drops the old one
local p = newPlayer()
I.Equip(p, { id = id("vest1") })
local before = #SPAWNED
hg.AddArmor(p, { "vest2", "helmet1" })
check(p:GetNW2Int("Vest") == id("vest2") and p:GetNW2Int("Helmet") == id("helmet1"), "4: loadout pieces adopted")
check(#SPAWNED == before + 1 and SPAWNED[#SPAWNED].class == "ent_armor_vest1", "4: the old vest dropped as Z-City's entity only")

-- 5. the face: a mask worn as an item refuses night vision through the inventory
local p = newPlayer()
I.Equip(p, { id = id("mask1") })
check(not I.Equip(p, { id = id("nightvision1") }), "5: night vision refused over the mask")
check(p.armors.face == "mask1" and #TOLD > 0, "5: mask kept, told why")
check(not I.Equip(p, { id = id("helmet9") }), "5: a helmet that rules the face out refused")

-- 6. Z-City's loot menu: a knocked-out player's piece goes to the looter, leaves his slot
local victim, looter = newPlayer(), newPlayer()
I.Equip(victim, { id = id("helmet1"), x = util.TableToJSON({ m = "mat/head_b" }) })
lootArmor(looter, victim, "head")
check(victim:GetNW2Int("Helmet") == 1 and victim.armors.head == nil, "6: left the victim")
check(looter:GetNW2Int("Helmet") == id("helmet1") and looter.armors.head == "helmet1", "6: the looter's item")
check(looter:GetNWString("ArmorMaterialshelmet1") == "mat/head_b", "6: its material followed")

-- 7. deaths, in both hook orders (DoPlayerDeath, then PostPlayerDeath)
local AIS_DEATH = function(ply) I.ZCityDeath(ply) end
hook.Add("DoPlayerDeath", "AdvInv_DeathBody", AIS_DEATH)
hook.Add("DoPlayerDeath", "Fake", ZC_DEATH.Fake)
hook.Add("DoPlayerDeath", "homigrad-inventory", ZC_DEATH.inv)
hook.Add("PostPlayerDeath", "homigrad-inventory", ZC_DEATH.post)
local orders = {
    { { "AdvInv_DeathBody", "Fake", "homigrad-inventory" }, { "AdvInv_ZCity", "homigrad-inventory" } },
    { { "homigrad-inventory", "Fake", "AdvInv_DeathBody" }, { "homigrad-inventory", "AdvInv_ZCity" } },
    { { "Fake", "AdvInv_DeathBody", "homigrad-inventory" }, { "homigrad-inventory", "AdvInv_ZCity" } },
    { { "homigrad-inventory", "AdvInv_DeathBody", "Fake" }, { "AdvInv_ZCity", "homigrad-inventory" } },
}
for n, o in ipairs(orders) do
    for _, mode in ipairs({ 3, 1 }) do
        CVARS.advinv_death_drop = mode
        local tag = "7." .. n .. " (drop " .. mode .. "): "
        local p = newPlayer()
        I.Equip(p, { id = id("vest1"), x = util.TableToJSON({ m = "mat/torso_b" }) })
        I.Equip(p, { id = id("helmet1") })
        I.Equip(p, { id = I.ClassID.w_weapon_ak, r = 30 })
        I.Equip(p, { id = I.ClassID.w_weapon_glock, r = 17 })
        p:Give("weapon_hands")
        p.active = p:GetWeapon("weapon_ak")
        p.ammo = { [1] = 60, [2] = 5 }
        p.AdvInvAmmoTypes = { ["9x19 mm parabellum"] = "9x19 mm Parabellum" }
        nextTick()
        ORDER.DoPlayerDeath, ORDER.PostPlayerDeath = o[1], o[2]
        p.alive = false
        hook.Run("DoPlayerDeath", p)
        hook.Run("PostPlayerDeath", p)
        nextTick()
        local rag = p:GetNWEntity("RagdollDeath")
        local ak
        for _, w in ipairs(SPAWNED) do end
        local inHand = rag and rag.inventory and nil
        -- the AK fell (a world weapon, nobody's), its slot freed; the Glock is on the body or still his
        local fallen = p.AdvInvFell and p.AdvInvFell.PrimaryWep and p.AdvInvFell.PrimaryWep.wep
        if mode >= 2 then
            check(fallen and not fallen.removed and fallen.owner == nil, tag .. "AK fell into the world")
            check(not (rag.AdvInvSlots and rag.AdvInvSlots.PrimaryWep), tag .. "AK not also on the body")
            check(rag.AdvInvSlots and rag.AdvInvSlots.SecondaryWep, tag .. "Glock on the body")
        else
            check(I.SlotID(p, "PrimaryWep") > 1 and I.SlotID(p, "SecondaryWep") > 1, tag .. "weapons still his")
            check(not fallen or fallen.removed, tag .. "no AK left in the world")
        end
        check(rag.inventory and rag.inventory.Weapons.weapon_ak == nil and rag.inventory.Weapons.weapon_glock == nil, tag .. "no inventory weapon in Z-City's body")
        check(rag.inventory.Weapons.weapon_hands ~= nil, tag .. "Z-City's own weapon still in its body")
        check(rag.inventory.Ammo[1] == nil and rag.inventory.Ammo[2] == 5, tag .. "inventory munitions out of Z-City's body")
        if mode >= 3 then
            check(rag.armors and rag.armors.torso == "vest1" and rag.armors.head == "helmet1", tag .. "Z-City draws the armour on the body")
            check(rag.AdvInvSlots.Vest and rag.AdvInvSlots.Helmet, tag .. "armour items on the body")
            check(rag:GetNWString("ArmorMaterialsvest1") == "mat/torso_b", tag .. "vest's material on the body")
            -- taken from the body with the inventory: off Z-City's body too
            I.BodyClear(rag, "Vest")
            check(rag.armors.torso == nil, tag .. "vest off Z-City's body when taken")
            -- taken with Z-City's loot menu: leaves the inventory's body
            local looter = newPlayer()
            lootArmor(looter, rag, "head")
            check(rag.AdvInvSlots.Helmet == nil and looter:GetNW2Int("Helmet") == id("helmet1"), tag .. "helmet looted with Z-City's menu")
        else
            check(not (rag.armors and rag.armors.torso), tag .. "armour that stays his not on the body")
            check(p:GetNW2Int("Vest") == id("vest1"), tag .. "vest still his")
        end
    end
end
CVARS.advinv_death_drop = 3
ORDER.DoPlayerDeath, ORDER.PostPlayerDeath = nil, nil

-- 8. a silent death (a round's restart): no body, and the inventory's weapons stay in their slots
-- (Z-City's PostPlayerDeath drops and hides every weapon it finds)
local p = newPlayer()
I.Equip(p, { id = id("vest1") })
I.Equip(p, { id = I.ClassID.w_weapon_ak, r = 30 })
TICK = TICK + 5
hook.Run("PlayerSilentDeath", p)
p.alive = false
hook.Run("PostPlayerDeath", p)
nextTick()
check(not I.IsBody(p:GetNWEntity("RagdollDeath")), "8: no body at a silent death")
check(I.SlotID(p, "PrimaryWep") == I.ClassID.w_weapon_ak, "8: the AK still in its slot")
check(not (p:GetNetVar("Inventory", {}).Weapons or {}).weapon_ak, "8: the AK not dropped by Z-City")

-- 8b. a weapon's old "dropped by" tag doesn't free a slot later
local a, c = newPlayer(), newPlayer()
I.Equip(a, { id = I.ClassID.w_weapon_ak, r = 30 })
local old = a:GetWeapon("weapon_ak")
a:DropWeapon(old)
nextTick()
I.ReleaseSlot(a, "PrimaryWep") -- (the dropped one is the item now)
I.Equip(a, { id = I.ClassID.w_weapon_ak, r = 30 }) -- another AK, in his slot
a:StripWeapon("weapon_ak") -- (not in his hands: dead, arrested...)
nextTick()
old.IsSpawned, old.init = false, false -- (Z-City's loot menu, from someone's body)
I.ZCityLootTake(c, old)
check(I.SlotID(a, "PrimaryWep") == I.ClassID.w_weapon_ak, "8b: the other AK stays in his slot")

-- 8c. a class sets the armour itself (ply.armors = { ... }): the item's piece goes back on, or into
-- the containers where a class piece (never dropped) is
local p = newPlayer()
I.Equip(p, { id = id("helmet1") })
I.Equip(p, { id = id("vest1") })
p.armors = { torso = "cmb_armor" }
REPEAT.AdvInv_ZCityArmour()
nextTick()
check(p.armors.head == "helmet1", "8c: helmet worn again")
check(p.armors.torso == "cmb_armor" and p:GetNW2Int("Vest") == 1 and #p.pockets == 1, "8c: vest into the containers")

-- 9. the spawn after standing up keeps the life; a real spawn wears the pieces again
local p = newPlayer()
I.Equip(p, { id = id("vest1") })
p.armors = {} -- (Z-City's "Player Spawn")
OverrideSpawn = true
hook.Run("PlayerSpawn", p)
nextTick()
check(p.armors.torso == nil, "9: standing up: nothing done")
OverrideSpawn = nil
hook.Run("PlayerSpawn", p)
nextTick()
check(p.armors.torso == "vest1", "9: a spawn wears the vest again")

-- 10. rounds: the next spawn resets
hook.Run("ZB_PreRoundStart")
check(p.AdvInvResetNextSpawn == true, "10: reset at the next spawn")

-- 11. a weapon taken with Z-City's loot menu from a knocked-out player: leaves his slot, into the looter's inventory
local victim, looter = newPlayer(), newPlayer()
I.Equip(victim, { id = I.ClassID.w_weapon_glock, r = 17 })
local w = victim:GetWeapon("weapon_glock")
victim:DropWeapon(w)
w.IsSpawned, w.init = false, false
check(I.ZCityLootTake(looter, w), "11: taken into the inventory")
check(I.SlotID(victim, "SecondaryWep") == 1, "11: left the victim's slot")
check(#looter.pockets == 1, "11: the looter has it")
-- 12. Z-City's own pickup hook asked first: the looted weapon still goes into the inventory
local looter = newPlayer()
local w = newEnt("weapon") w.class = "weapon_glock" w.IsSpawned, w.init = false, false
ORDER.PlayerCanPickupWeapon = { "homigrad-weapons", "AdvInv_WorldWeapons" }
ZC_TOOK = false
local r = hook.Run("PlayerCanPickupWeapon", looter, w)
check(r == false and not ZC_TOOK and #looter.pockets == 1, "12: into the inventory although Z-City's hook ran first")
ORDER.PlayerCanPickupWeapon = nil

-- 13. coop: saved at the map's end, back on the next map, nothing given twice
CVARS.advinv_death_drop = 3
local a = newPlayer() a.sid = "STEAM_0:1:42"
I.Equip(a, { id = id("vest1"), x = util.TableToJSON({ m = "mat/torso_b" }) })
I.Equip(a, { id = I.ClassID.w_weapon_ak, r = 30 })
table.insert(a.pockets, { id = I.ClassID.box_9mm, r = 60 })
a.ammo = { [1] = 60 }
hg.CoopPersistence.SavePlayerData(a)
local key = hg.CoopPersistence.PendingSave["STEAM_0:1:42"].AdvInvRecord
check(key and RECORDS[key] ~= nil, "13: the inventory saved, its record named in Z-City's save")
check(a:GetNW2Int("Vest") == 1 and I.SlotID(a, "PrimaryWep") == 1 and #a.pockets == 0 and a.AdvInvResetNextSpawn, "13: emptied once saved (Z-City kills him now)")
-- another player saved at two map ends: one record kept
local e13 = newPlayer() e13.sid = "STEAM_0:1:44"
hg.CoopPersistence.SavePlayerData(e13)
hg.CoopPersistence.SavePlayerData(e13)
local n13 = 0 for k in pairs(RECORDS) do if string.find(k, "zcity_coop:STEAM_0:1:44:", 1, true) == 1 then n13 = n13 + 1 end end
check(n13 == 1, "13: the older record replaced")
-- the next map: a fresh player, Z-City's save loaded
local b = newPlayer() b.sid = "STEAM_0:1:42"
hg.CoopPersistence.LoadedData = table.Copy(hg.CoopPersistence.PendingSave)
local before = #SPAWNED
GIVEN_AMMO = {}
hg.CoopPersistence.RestorePlayerData(b)
local aks = 0 for _, w in ipairs(b.weps) do if w.class == "weapon_ak" then aks = aks + 1 end end
check(b:GetNW2Int("Vest") == id("vest1") and b.armors.torso == "vest1", "13: vest back as the item, worn")
check(I.SlotID(b, "PrimaryWep") == I.ClassID.w_weapon_ak and aks == 1, "13: AK back once")
check(#b.pockets == 1 and GIVEN_AMMO["9x19 mm Parabellum"] == nil, "13: munitions back as the box only")
check(#SPAWNED == before, "13: no vest dropped by a second one")
check(hg.CoopPersistence.LoadedData["STEAM_0:1:42"].Ammo["9x19 mm Parabellum"] == 60, "13: Z-City's save left as it was")
-- a character system saves inventories itself: nothing saved twice
OWNER_ID = 7
local c = newPlayer() c.sid = "STEAM_0:1:43"
hg.CoopPersistence.SavePlayerData(c)
check(hg.CoopPersistence.PendingSave["STEAM_0:1:43"].AdvInvRecord == nil, "13: not saved twice with a character system")
OWNER_ID = nil
hg.CoopPersistence.ClearSavedData()
local left = 0 for k in pairs(RECORDS) do if string.find(k, "zcity_coop:", 1, true) == 1 then left = left + 1 end end
check(left == 0, "13: forgotten with Z-City's save")
-- 14. Z-City's newer equipment (the worn piece is the entity)
local function eid(c) return I.ClassID[ZC.EquipByClass[c]] end
local function wornCount(holder, class)
    local n = 0
    for _, i in ipairs(holder:GetNetVar("zc_equipment", {})) do local e = Entity(i) if e and not e.removed and e.class == class then n = n + 1 end end
    return n
end
check(eid("ent_new_armor_vest9") and eid("ent_new_armor_helmet9") and eid("ent_new_nvg9"), "14: pieces registered")
check(scripted_ents.STORED[ZC.EquipByClass.ent_new_nvg9].AdvInvCategory == "NVGs", "14: eyes -> NVG slot")
check(ZCENTS.ent_zcity_equipment_base.t.Wear == ZCENTS.ent_zcity_equipment_base.t.AdvInvWear, "14: Wear wrapped")
local p = newPlayer()
check(I.Equip(p, { id = eid("ent_new_armor_vest9") }), "14.1 equip through the inventory")
check(wornCount(p, "ent_new_armor_vest9") == 1, "14.1 the entity made and worn")
check(I.Equip(p, { id = eid("ent_new_armor_helmet9") }), "14.1 helmet too")
check(not I.Equip(p, { id = eid("ent_new_nvg9") }), "14.1 NVG refused: the helmet covers the eyes")
I.TakeOff(p, "Helmet")
check(wornCount(p, "ent_new_armor_helmet9") == 0, "14.2 taken off: entity gone")
-- Z-City's entity used: adopted (one entity worn)
local g = ents.Create("ent_new_armor_helmet9")
g:Use(p)
check(p:GetNW2Int("Helmet") == eid("ent_new_armor_helmet9") and wornCount(p, "ent_new_armor_helmet9") == 1 and g.removed, "14.3 used: adopted, one entity")
-- another copy of the class, not worn, taken off: the worn one stays, so does the slot
local stray = ents.Create("ent_new_armor_helmet9") stray.Respawned = true
stray:Unwear(p)
check(p:GetNW2Int("Helmet") == eid("ent_new_armor_helmet9") and wornCount(p, "ent_new_armor_helmet9") == 1, "14.3b an unworn copy doesn't free the slot")
-- dropped by Z-City: its entity is the item, the slot freed
local w
for _, i in ipairs(p:GetNetVar("zc_equipment")) do if Entity(i).class == "ent_new_armor_helmet9" then w = Entity(i) end end
w:Unwear(p)
check(p:GetNW2Int("Helmet") == 1 and not w.removed and wornCount(p, "ent_new_armor_helmet9") == 0, "14.4 dropped by Z-City")
-- deaths, both orders of Z-City's and the inventory's hooks
for n, its in ipairs({ { "TransferEquipment", "AdvInv_ZCity", "AdvInv_ZCityEquip", "TransferMats" }, { "AdvInv_ZCityEquip", "AdvInv_ZCity", "TransferMats", "TransferEquipment" } }) do
    for _, mode in ipairs({ 3, 1 }) do
        for _, post in ipairs({ { "AdvInv_ZCity", "homigrad-inventory" }, { "homigrad-inventory", "AdvInv_ZCity" } }) do
            CVARS.advinv_death_drop = mode
            local tag = "14.5/" .. n .. "/" .. mode .. "/" .. post[1] .. ": "
            local q = newPlayer()
            I.Equip(q, { id = eid("ent_new_armor_vest9") })
            nextTick()
            ORDER.ItemsTransfered, ORDER.PostPlayerDeath = its, post
            ORDER.DoPlayerDeath = { "AdvInv_DeathBody", "Fake", "homigrad-inventory" }
            q.alive = false
            hook.Run("DoPlayerDeath", q)
            hook.Run("PostPlayerDeath", q)
            nextTick()
            local rag = q:GetNWEntity("RagdollDeath")
            if mode >= 3 then
                check(rag.AdvInvSlots and rag.AdvInvSlots.Vest, tag .. "item on the body")
                check(wornCount(rag, "ent_new_armor_vest9") == 1 and wornCount(q, "ent_new_armor_vest9") == 0, tag .. "one entity, on the ragdoll")
                I.BodyClear(rag, "Vest")
                check(wornCount(rag, "ent_new_armor_vest9") == 0, tag .. "taken: entity gone from the ragdoll")
            else
                check(q:GetNW2Int("Vest") == eid("ent_new_armor_vest9"), tag .. "item still his")
                check(wornCount(rag, "ent_new_armor_vest9") == 0 and wornCount(q, "ent_new_armor_vest9") == 0, tag .. "no entity left on the ragdoll or on him")
                q.alive = true
                hook.Run("PlayerSpawn", q)
                nextTick()
                check(wornCount(q, "ent_new_armor_vest9") == 1, tag .. "worn again at the spawn")
            end
        end
    end
end
ORDER.ItemsTransfered, ORDER.PostPlayerDeath, ORDER.DoPlayerDeath = nil, nil, nil
CVARS.advinv_death_drop = 3
-- taken from a body with Z-City's loot menu (Unwear on the body, Use by the looter)
local q, looter = newPlayer(), newPlayer()
I.Equip(q, { id = eid("ent_new_armor_vest9") })
q.alive = false
hook.Run("DoPlayerDeath", q) hook.Run("PostPlayerDeath", q) nextTick()
local rag = q:GetNWEntity("RagdollDeath")
local e = Entity(rag:GetNetVar("zc_equipment")[1])
e:Unwear(rag)
e:Use(looter)
check(rag.AdvInvSlots.Vest == nil and looter:GetNW2Int("Vest") == eid("ent_new_armor_vest9") and wornCount(looter, "ent_new_armor_vest9") == 1, "14.6 looted with Z-City's menu")
-- a piece's wear goes with the item: taken off, put on again
local d = newPlayer()
I.Equip(d, { id = eid("ent_new_armor_vest9") })
local worn9 = Entity(d:GetNetVar("zc_equipment")[1])
worn9.FrontPlate.Durability = 40
worn9.Durability = 55
local it9 = I.TakeOff(d, "Vest")
I.Equip(d, it9)
local again = Entity(d:GetNetVar("zc_equipment")[1])
check(again ~= worn9 and again.FrontPlate.Durability == 40 and again.Durability == 55, "14.8 the wear kept with the item")
-- Z-City takes a piece off a dead player who has no ragdoll (it removes it): not a drop, the item stays his
d.alive = false
again:Unwear(d)
check(d:GetNW2Int("Vest") == eid("ent_new_armor_vest9"), "14.9 a dead wearer's piece stays his item")
-- the item without its entity at death (removed meanwhile): the body's ragdoll gets one
local r7 = newPlayer()
I.Equip(r7, { id = eid("ent_new_armor_vest9") })
for _, i in ipairs(r7:GetNetVar("zc_equipment")) do Entity(i).removed = true end
r7:SetNetVar("zc_equipment", {})
r7.alive = false
hook.Run("DoPlayerDeath", r7) hook.Run("PostPlayerDeath", r7) nextTick()
local rag7 = r7:GetNWEntity("RagdollDeath")
check(rag7.AdvInvSlots.Vest and wornCount(rag7, "ent_new_armor_vest9") == 1, "14.7 the body's ragdoll wears the piece it holds")
check(#ERRORS == 0, "no Lua error: " .. tostring(ERRORS[1]))
""")

fails = list(L.globals().FAILS.values())
for f in fails:
    print("FAIL", f)
print("zcity bridge:", "ok" if not fails else f"{len(fails)} failed")
sys.exit(1 if fails else 0)
