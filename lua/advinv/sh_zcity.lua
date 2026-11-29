--[[
    Z-City (Workshop 3657285193, written against its "Release 1.4.2"). Its "homigrad" systems
    (ragdolls, organism damage, armour, its own inventory and loot menu) load in every gamemode but
    ixhl2rp: this bridge works wherever they are (global hg), DarkRP included; its round gamemode
    (zcity, global zb) adds rounds and loadouts. Nothing is registered or changed without Z-City.

    - Its armour (hg.armor) becomes inventory gear, worn through Z-City: protection, wear, drawing,
      helmet and mask overlays, voice effects stay Z-City's (sv_zcity.lua). One item per piece that
      can lie on the ground (ent_armor_<key>): torso -> vest, head -> helmet, face -> gas mask (its
      night vision -> NVG slot), ears -> radio. Class pieces (Combine, HEV: never dropped, given to a
      class only) stay Z-City's.
    - Knocked down (its "fake" ragdoll), a player's gear is drawn on that ragdoll; Z-City draws its
      own weapons on the body itself, the inventory doesn't draw them a second time (cl_zcity.lua).
    - HL2 grenades are not the inventory's grenade items there: Z-City turns their ammunition into
      its own grenade weapon.
    - The load slowdown (sh_load.lua), when on, goes through Z-City's own speed: Z-City already slows
      a player down by the weight of his weapons, munitions and armour, so advinv_load_slowdown is
      best left off there.
--]]
local I = AdvInv
I.ZC = I.ZC or { ByKey = {}, ByClass = {}, Placement = {} }
local ZC = I.ZC

function ZC.Active() return istable(hg) and istable(hg.armor) end

-- Z-City's own gamemode (its rounds, its loadouts as the reserve), not only its systems in another
-- gamemode (global zb is made by its systems everywhere: its modes only in the gamemode)
function ZC.Gamemode()
    return ZC.Active() and (engine.ActiveGamemode() == "zcity" or (istable(zb) and istable(zb.modes) and next(zb.modes) ~= nil))
end

-- Standing up from Z-City's ragdoll respawns the player (hg.FakeUp: ply:Spawn() with its global
-- OverrideSpawn set), and so do its admin "respawn here" tools: the same life goes on, the spawn
-- hooks leave his inventory alone.
function I.SpawnKeepsLife()
    return OverrideSpawn == true
end

local SLOT = { torso = "Vest", head = "Helmet", face = "Gasmask", ears = "Radio" }
local BASE = { Helmet = "advinv_base_helmet", Vest = "advinv_base_vest" }
local MASS = { Helmet = 13, Vest = 45, Gasmask = 5, NVGs = 4, Radio = 3 } -- (as JMod's pieces: sh_jmod.lua)
local CATEGORY = { "Inventory: Z-City", "Inventaire : Z-City" }

local function slotOf(placement, key, data)
    if placement == "face" and (data.NVGRender ~= nil or string.find(key, "nightvision", 1, true)) then return "NVGs" end
    return SLOT[placement]
end

-- Where Z-City draws a piece (sh_equiprender.lua: its offset and angles in the bone's frame), as an
-- inventory fit; a worn model of its own (not the one on the ground) is rigged: it follows the
-- skeleton (nil: bonemerged), unless Z-City says not to bonemerge it.
local function attachOf(data)
    if isstring(data.model) and data.model ~= data[2] and not data.nobonemerge then return nil end
    return {
        bone = isstring(data.bone) and data.bone or "ValveBiped.Bip01_Head1",
        pos = isvector(data[3]) and data[3] or Vector(0, 0, 0),
        ang = isangle(data[4]) and data[4] or Angle(0, 0, 0),
        scale = tonumber(data.scale) or 1,
    }
end

-- Z-City draws a player (his armour, its newer pieces) only through its render override, put on him
-- at each spawn (its player_spawn event). A player it missed (just joined: his first spawn reached
-- this client before he did) has none until his next spawn: the inventory draws his pieces meanwhile.
function ZC.Renders(owner)
    if SERVER or not IsValid(owner) then return true end
    if owner:IsPlayer() then return owner.RenderOverride ~= nil end
    return true -- (bodies, knocked-down players' ragdolls: Z-City gives each its own when made)
end

-- Does Z-City draw this piece on owner (a player, a body, the ragdoll of a knocked-down player,
-- where Z-City draws that player's armour: cl_zcity.lua names him)? Then the inventory doesn't.
function ZC.Draws(owner, placement, key)
    if not (IsValid(owner) and owner.GetNetVar) then return false end
    if not ZC.Renders(owner) then return false end
    local a = owner:GetNetVar("Armor")
    if istable(a) and a[placement] == key then return true end
    local ply = owner.advinvZCPlayer
    a = IsValid(ply) and ply:GetNetVar("Armor")
    return istable(a) and a[placement] == key
end

local function register(placement, key, data)
    if data.inbuilt or data.nodrop or data.whitelistClasses then return end -- (a class's own)
    if not (isstring(data[2]) and data[2] ~= "") then return end
    local cat = slotOf(placement, key, data)
    if not cat then return end
    local class = "advinv_zc_" .. string.gsub(string.lower(key), "[^%w_]", "_")
    local ENT = { Type = "anim", Base = BASE[cat] or "advinv_base_gear" }
    local name = CLIENT and language.GetPhrase(key) or key
    ENT.PrintName = (isstring(name) and name ~= "") and name or key
    ENT.Category = I.T(CATEGORY[1], CATEGORY[2])
    ENT.Author = "Z-City (Workshop 3657285193)"
    ENT.Spawnable = false -- (Z-City's own entities are in the spawn menu: picked up, they become this item)
    ENT.AdvInvCategory = cat
    ENT.Model = data[2] -- as it lies on the ground
    ENT.AdvInvWornModel = (isstring(data.model) and data.model ~= "") and data.model or data[2]
    ENT.getGearModelPath = function(self) return self.AdvInvWornModel or self.Model end
    ENT.Mass = MASS[cat] or 5
    ENT.Armor = 0 -- (Z-City protects)
    if cat ~= "Helmet" then ENT.MaxLoad = 0 end
    ENT.Attach = attachOf(data)
    ENT.AdvInvZCKey = key
    -- its look: Z-City paints its pieces (their models have no material of their own: SetSubMaterial),
    -- in the variant the wearer has (ArmorMaterials/ArmorSkins); on the ground and in icons its first
    local mat = istable(data.material) and data.material[1] or data.material
    if isstring(mat) and mat ~= "" then
        ENT.ItemMaterial = mat
        ENT.ItemMaterialWhole = true -- (its model's own material is missing: painted, not hidden)
        ENT.IconAsWorn = true -- (its icon drawn with that material: cl_gearicon.lua)
    end
    local function lookOwner(owner)
        if IsValid(owner) and IsValid(owner.advinvOwner) then return owner.advinvOwner end -- (a preview: cl_inventory.lua)
        if IsValid(owner) and owner.advinvPreview and CLIENT then return LocalPlayer() end
        if IsValid(owner) and IsValid(owner.advinvZCPlayer) then return owner.advinvZCPlayer end
        return owner
    end
    ENT.WornMaterial = function(owner)
        local o = lookOwner(owner)
        local m = IsValid(o) and o:GetNWString("ArmorMaterials" .. key, "") or ""
        return m ~= "" and m or ENT.ItemMaterial
    end
    ENT.WornSkin = function(owner)
        local o = lookOwner(owner)
        return IsValid(o) and o:GetNWInt("ArmorSkins" .. key, 0) or 0
    end
    -- a piece another worn piece rules out (the same part of the body, Z-City's restrictions): refused
    ENT.CanBeEquipped = function(_, ply) return ZC.CanWear == nil or ZC.CanWear(ply, key) end
    -- Z-City draws it where it is worn (players, their ragdolls, bodies); the inventory only in its
    -- previews, and on a body of its own (Z-City made none)
    ENT.HideWhenWorn = function(owner) return ZC.Draws(owner, placement, key) end
    scripted_ents.Register(ENT, class)
    I.Items[class] = true
    ZC.ByKey[key], ZC.ByClass[class], ZC.Placement[key] = class, key, placement
end

--[[
    Z-City's newer equipment (equipment_system: ent_new_armor_*, ent_new_nvg_base, on the base
    ent_zcity_armor_base): the worn piece is the entity itself, parented to its wearer. Each piece for
    the head, the torso or the eyes is an item too; the inventory makes and removes the entity when
    the item is put on or taken off (sv_zcity.lua). Pieces for the limbs only stay Z-City's, so do
    its clothes (ent_zcity_clothes_base: the look of the playermodel, not gear).
--]]
ZC.EquipByClass = ZC.EquipByClass or {}
ZC.EquipOfItem = ZC.EquipOfItem or {}

local function equipSlot(so)
    if not istable(so) or not isnumber(ZC_ARMOR_SLOT_HEAD) then return end
    if so[ZC_ARMOR_SLOT_HEAD] then return "Helmet" end
    if so[ZC_ARMOR_SLOT_TORSO] or so[ZC_ARMOR_SLOT_BELLY] then return "Vest" end
    if so[ZC_ARMOR_SLOT_EYES] then return "NVGs" end
    if so[ZC_ARMOR_SLOT_FACE] then return "Gasmask" end
    if so[ZC_ARMOR_SLOT_EARS] then return "Radio" end
end

-- the entity of that class owner wears (a player, a body, a knocked-down player's ragdoll: his)
function ZC.WornEquip(owner, class)
    if not (IsValid(owner) and owner.GetNetVar) then return end
    for _, who in ipairs({ owner, owner.advinvZCPlayer }) do
        if IsValid(who) then
            for _, idx in ipairs(who:GetNetVar("zc_equipment", {}) or {}) do
                local e = Entity(idx)
                if IsValid(e) and e:GetClass() == class then return e end
            end
        end
    end
end

local function registerEquip(class, t)
    local cat = equipSlot(t.SlotOccupation)
    if not (cat and isstring(t.Model) and t.Model ~= "") then return end
    local item = "advinv_zce_" .. string.gsub(string.lower(class), "[^%w_]", "_")
    local ENT = { Type = "anim", Base = BASE[cat] or "advinv_base_gear" }
    ENT.PrintName = (isstring(t.PrintName) and t.PrintName ~= "") and t.PrintName or class
    ENT.Category = I.T(CATEGORY[1], CATEGORY[2])
    ENT.Author = "Z-City (Workshop 3657285193)"
    ENT.Spawnable = false
    ENT.AdvInvCategory = cat
    ENT.Model = t.Model
    local m = istable(t.Male) and t.Male or {}
    ENT.AdvInvWornModel = (isstring(m.Model) and m.Model ~= "") and m.Model or t.Model
    ENT.getGearModelPath = function(self) return self.AdvInvWornModel or self.Model end
    if not m.BoneMerge then
        ENT.Attach = {
            bone = isstring(m.ParentBone) and m.ParentBone or "ValveBiped.Bip01_Spine2",
            pos = isvector(m.OffsetPos) and m.OffsetPos or Vector(0, 0, 0),
            ang = isangle(m.OffsetAng) and m.OffsetAng or Angle(0, 0, 0),
            scale = tonumber(m.ModelSize) or 1,
        }
    end
    ENT.Mass = MASS[cat] or 5
    ENT.Armor = 0 -- (Z-City protects)
    if cat ~= "Helmet" then ENT.MaxLoad = 0 end
    ENT.AdvInvZCEquip = class
    ENT.CanBeEquipped = function(_, ply) return ZC.CanWearEquip == nil or ZC.CanWearEquip(ply, class) end
    ENT.HideWhenWorn = function(owner) return ZC.Renders(owner) and ZC.WornEquip(owner, class) ~= nil end
    scripted_ents.Register(ENT, item)
    I.Items[item] = true
    ZC.EquipByClass[class], ZC.EquipOfItem[item] = item, class
end

-- (when the game starts: Z-City's tables are filled when its files load)
function ZC.Register()
    if not ZC.Active() then return end
    I.ZCityActive = true
    -- HL2's grenade ammunition is Z-City's: any change of it becomes its own grenade weapon (and the
    -- reserve 0), so HL2 grenades are not the inventory's grenade items there (sh_grenades.lua)
    for class, ammo in pairs(I.Grenades or {}) do
        if isstring(ammo) and string.lower(ammo) == "grenade" then I.Grenades[class] = nil end
    end
    for tablePlacement, pieces in pairs(hg.armor) do
        if istable(pieces) then
            for key, data in pairs(pieces) do
                if isstring(key) and istable(data) and not ZC.ByKey[key] then
                    register(isstring(data[1]) and data[1] or tablePlacement, key, data)
                end
            end
        end
    end
    -- (its newer equipment is registered on Initialize too: this runs again when the items are built.
    -- Its Initialize hook may be stopped by its own LoadMapPoints; it then loads it on its first
    -- Think, after the items are numbered on a dedicated server: that first-Think step of Z-City is
    -- run now, which only fires its HG_BaseHitBoxSetLoaded, whose one hook loads that equipment)
    if not HG_BaseHitBoxSetLoaded then
        local think = hook.GetTable().Think
        local first = think and think.RemoveMeHitbox
        if isfunction(first) then
            local ok, err = pcall(first)
            if not ok then ErrorNoHalt("[AdvInv] Z-City: " .. tostring(err) .. "\n") end
        end
    end
    for class, e in pairs(scripted_ents.GetList()) do
        if class ~= "ent_zcity_armor_base" and not ZC.EquipByClass[class] and istable(e.t)
            and scripted_ents.IsBasedOn(class, "ent_zcity_armor_base") then
            registerEquip(class, e.t)
        end
    end
end
hook.Add("Initialize", "AdvInv_ZCity", ZC.Register)
hook.Add("AdvInv_RegisterItems", "AdvInv_ZCity", ZC.Register)

-- the load slowdown as a factor of Z-City's own speed (it sets the speed itself, after the others)
hook.Add("HG_MovementCalc_2", "AdvInv_Load", function(mul, ply)
    if not (istable(mul) and isnumber(mul[1]) and IsValid(ply) and I.SpeedFactor) then return end
    local f = I.SpeedFactor(ply)
    if f < 1 then mul[1] = mul[1] * f end
end)
