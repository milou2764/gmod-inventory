--[[
    Z-City, server side (sh_zcity.lua says what the bridge does). Z-City's files are not changed:
    hg.AddArmor, hg.DropArmor and hg.DropArmorForce are wrapped (Z-City's files loaded again are
    wrapped again), its hooks are listened to.

    Armour: a Z-City piece worn as an item is in Z-City's ply.armors, as when Z-City puts it on.
      - put on through the inventory: Z-City puts it on (hg.AddArmor) with the item's material,
        skin, disguise and wear (its state, item.x);
      - put on by Z-City (its entity used, a round's loadout, taken from a body or a crate with its
        loot menu): the item goes into its slot; what that slot held makes room (into the
        containers, else on the ground), as Z-City drops the piece it replaces;
      - dropped by Z-City (its equipment menu, a piece replacing it): its entity is the item now,
        the slot is freed; taken from a knocked-out player or from a body with Z-City's loot menu:
        it leaves that slot or that body.
    Death: Z-City's ragdoll is the body (sv_death.lua). The weapon in the hands falls into its hand
      as Z-City drops it (the item, lying there); the inventory's other weapons are taken away before
      Z-City hides the player's weapons in the body: they are on the body as items. Z-City draws its
      armour on the body. Z-City's own loot menu (right click + Use) still shows what is Z-City's
      (weapons given by code, attachments); the inventory's munitions are taken out of it (they are
      boxes on the body, or still his). Z-City's ragdolls stay as long as Z-City keeps them:
      advinv_death_loot_time and advinv_death_body_max only count the inventory's own bodies.
    Munitions (zcity gamemode): Z-City hands them out as the game's reserve (its rounds' loadouts,
      its ammo boxes, its loot menu, a magazine unloaded): those rounds become ammo boxes
      (sv_containers.lua). In another gamemode the inventory's own rule stays (a loadout's rounds
      are not boxes to give away). HL2 grenades are Z-City's (sh_zcity.lua).
    A silent death (a round's restart) takes the inventory's weapons away first: Z-City would drop
      and hide them. Armour a Z-City class sets itself is checked every second (put on again, or
      into the containers where a class piece is).
    Weapons taken with Z-City's loot menu go into the inventory (sv_generic.lua). The attachments
      of its guns and the charges of its medicine stay with the item.
    Rounds (zcity gamemode): advinv_zcity_round_reset 1 (default) empties every inventory when a
      round starts (Z-City gives its loadouts then). The gamemode runs no PlayerLoadout: the
      inventory's weapons are given back at the spawn.
--]]
local I = AdvInv
local ZC = I.ZC
local FLAGS = { FCVAR_ARCHIVE, FCVAR_NOTIFY }

local roundReset = CreateConVar("advinv_zcity_round_reset", "1", FLAGS,
    "Z-City rounds: every inventory is emptied when a round starts (its loadouts are given then)", 0, 1)

local busy = 0       -- inside our own calls of Z-City's armour functions
local silent = {}    -- [ply]: Z-City took the piece off itself: its slot is freed, nothing undone
local adopting = {}  -- [ply]: a piece Z-City put on goes into its slot (no check, no second wear)

local function quiet(f, ...)
    local r = { pcall(f, ...) }
    if not r[1] then ErrorNoHalt("[AdvInv] Z-City: " .. tostring(r[2]) .. "\n") return end
    return unpack(r, 2)
end

local function pieceData(key)
    local plc = ZC.Placement[key]
    local t = plc and istable(hg) and istable(hg.armor) and hg.armor[plc]
    return t and t[key], plc
end

local function keyOfItem(item)
    local class = item and I.IDClass[item.id]
    return class and ZC.ByClass[class]
end

-- the Z-City piece in holder's gear slot cat (a player or a body), if any
local function keyIn(holder, cat)
    if holder.AdvInvSlots then return keyOfItem(holder.AdvInvSlots[cat]) end -- (a body)
    local class = I.IDClass[holder:GetNW2Int(cat)]
    return class and ZC.ByClass[class]
end

local function slotHolding(holder, key)
    for cat in pairs(I.GearCat) do
        if keyIn(holder, cat) == key then return cat end
    end
end

local function worn(ent, key)
    local plc = ZC.Placement[key]
    return plc ~= nil and istable(ent.armors) and ent.armors[plc] == key
end

local function readState(x)
    local t = isstring(x) and x ~= "" and util.JSONToTable(x)
    return istable(t) and t or {}
end

-- the piece's look and wear on ent (material, skin, a mask's disguise, its wear), over what the item
-- kept (Z-City clears a dead player's materials once its body has them)
local function stateOf(ent, key, old)
    local s = readState(old)
    local mat = ent:GetNWString("ArmorMaterials" .. key, "")
    if mat ~= "" then s.m = mat end
    local skin = ent:GetNWInt("ArmorSkins" .. key, 0)
    if skin > 0 then s.s = skin end
    local _, plc = pieceData(key)
    if plc == "face" and ent.GetNetVar then s.z = ent:GetNetVar("zableval_masku", false) and true or nil end
    local h = istable(ent.armors_health) and ent.armors_health[key]
    if isnumber(h) then s.h = h end
    return s
end

local function applyState(ply, key, s)
    if isstring(s.m) and s.m ~= "" then ply:SetNWString("ArmorMaterials" .. key, s.m) end
    if isnumber(s.s) then ply:SetNWInt("ArmorSkins" .. key, s.s) end
    if s.z and ply.SetNetVar then ply:SetNetVar("zableval_masku", true) end
    if isnumber(s.h) then
        ply.armors_health = ply.armors_health or {}
        ply.armors_health[key] = s.h
    end
end

-- the state of ply's piece in slot cat, kept in the slot (what a death or Z-City's own transfer
-- would clear): written a tick after it is put on (Z-City's loot menu copies the material then)
local function keepState(ply, cat)
    timer.Simple(0, function()
        if not IsValid(ply) then return end
        local key = keyIn(ply, cat)
        if not (key and worn(ply, key)) then return end
        ply.AdvInvSlotExtra = ply.AdvInvSlotExtra or {}
        ply.AdvInvSlotExtra[cat] = util.TableToJSON(stateOf(ply, key, ply.AdvInvSlotExtra[cat]))
    end)
end

---------------------------------------------------------------- the inventory puts it on, takes it off

-- Z-City puts on the piece of ply's slot cat, with the item's state. Refused by Z-City meanwhile
-- (another addon's CanEquipArmor, its drop delay): the item leaves the slot again.
local function wear(ply, cat)
    local key = keyIn(ply, cat)
    if not (key and ZC.RawAdd and ply:Alive()) then return end
    ply.armors = ply.armors or {}
    if worn(ply, key) then return end
    busy = busy + 1
    quiet(ZC.RawAdd, ply, key)
    busy = busy - 1
    if worn(ply, key) then
        applyState(ply, key, readState(ply.AdvInvSlotExtra and ply.AdvInvSlotExtra[cat]))
        ply:SyncArmor()
        return
    end
    timer.Simple(0, function()
        if not (IsValid(ply) and keyIn(ply, cat) == key) or worn(ply, key) then return end
        local item = I.TakeOff(ply, cat)
        if item and not I.Store(ply, item) then I.SpawnItem(item, I.DropPos(ply)) end
    end)
end

hook.Add("AdvInv_GearEquipped", "AdvInv_ZCity", function(ply, cat)
    if adopting[ply] or not ZC.Active() then return end
    wear(ply, cat)
end)

hook.Add("AdvInv_GearTakenOff", "AdvInv_ZCity", function(ply, cat, item)
    local key = keyOfItem(item)
    if not (key and ZC.Active()) then return end
    item.x = util.TableToJSON(stateOf(ply, key, item.x))
    -- Z-City took it off itself (dropped as its entity, looted), or a death: Z-City's own transfer
    -- moves it to its body (ItemsTransfered below)
    if silent[ply] or ply.AdvInvZCDying then return end
    if not worn(ply, key) then return end
    local data, plc = pieceData(key)
    ply.armors[plc] = nil
    if data and data.voice_change and istable(eightbit) and eightbit.EnableEffect and ply.UserID then
        eightbit.EnableEffect(ply:UserID(), ply.PlayerClassName == "furry" and eightbit.EFF_PROOT or 0)
    end
    if plc == "face" and cat ~= "NVGs" and ply.SetNetVar then ply:SetNetVar("zableval_masku", false) end
    ply:SyncArmor()
end)

-- The inventory is emptied (a reset, another character): its pieces leave Z-City too.
hook.Add("AdvInv_SlotsReset", "AdvInv_ZCity", function(ply)
    if not ZC.Active() then return end
    local changed = false
    for cat in pairs(I.GearCat) do
        local key = keyIn(ply, cat)
        if key and worn(ply, key) then
            ply.armors[ZC.Placement[key]] = nil
            changed = true
        end
    end
    if changed and ply.SyncArmor then ply:SyncArmor() end
end)

-- Another piece worn as an item covers the same part (a mask and night vision: the face), or Z-City
-- rules one out with the other: refused. Z-City's own rules too (its restrictions, its classes,
-- CanEquipArmor of other addons).
function ZC.CanWear(ply, key)
    if adopting[ply] then return true end
    local data, plc = pieceData(key)
    if not (data and IsValid(ply)) then return false end
    if isfunction(hg.CanEquipArmorPiece) and not hg.CanEquipArmorPiece(ply, key) then return false end
    if istable(data.whitelistClasses) and not data.whitelistClasses[ply.PlayerClassName] then return false end
    if hook.Run("CanEquipArmor", ply, key) == false then return false end
    for cat in pairs(I.GearCat) do
        local other = keyIn(ply, cat)
        if other and other ~= key then
            local odata, oplc = pieceData(other)
            if odata and (oplc == plc
                or (istable(data.restricted) and table.HasValue(data.restricted, oplc))
                or (istable(odata.restricted) and table.HasValue(odata.restricted, plc))) then
                local id = I.ClassID[ZC.ByKey[other]]
                I.Tell(ply, I.L("jmod_covers", id and I.Info(id).name or other))
                return false
            end
        end
    end
    return true
end

---------------------------------------------------------------- Z-City puts it on, takes it off

-- A piece Z-City put on ply goes into its slot (what the slot held makes room: into the
-- containers, else on the ground). Not possible (the playermodel's own headgear...): Z-City's own.
local function adopt(ply, key)
    local id = I.ClassID[ZC.ByKey[key] or ""]
    local cat = id and I.Info(id).cat
    if not cat or slotHolding(ply, key) then return end
    if I.HasBuiltInGear and I.HasBuiltInGear(ply, cat) then return end -- (stays Z-City's)
    if I.SlotID(ply, cat) > 1 then
        local old, contents = I.TakeOff(ply, cat)
        if old then
            if I.KeepContentsThatStay then I.KeepContentsThatStay(ply, contents) end -- (a job's, a loadout's)
            local stored = (contents == nil or #contents == 0) and I.Store(ply, old)
            if not stored then I.SpawnItem(old, I.DropPos(ply), contents) end
        end
    end
    adopting[ply] = true
    local ok = quiet(I.Equip, ply, { id = id, r = 0, a = 0 })
    adopting[ply] = nil
    if ok then keepState(ply, cat) end
end

local function addArmor(ply, equipment, ent, ...)
    if busy > 0 or not (isstring(equipment) and IsValid(ply) and ply:IsPlayer()) then
        return ZC.RawAdd(ply, equipment, ent, ...) -- (a list: Z-City puts each on through this again)
    end
    local key = string.Replace(equipment, "ent_armor_", "")
    local r = { ZC.RawAdd(ply, equipment, ent, ...) }
    if r[1] and ZC.ByKey[key] and ply:Alive() and worn(ply, key) then adopt(ply, key) end
    return unpack(r)
end

-- Z-City dropped ply's piece as its own entity (its menu, a piece replacing it): the entity is
-- the item now, its slot is freed.
local function dropArmor(ply, equipment, ...)
    local cat = IsValid(ply) and ply:IsPlayer() and isstring(equipment) and slotHolding(ply, equipment) or nil
    local r = { ZC.RawDrop(ply, equipment, ...) }
    if cat and r[1] and not worn(ply, equipment) then
        silent[ply] = true
        quiet(I.TakeOff, ply, cat)
        silent[ply] = nil
    end
    return unpack(r)
end

-- Z-City dropped a piece off a player or a body (its admin tools, a body destroyed...): the same.
local function dropArmorForce(ent, equipment, ...)
    local holder = IsValid(ent) and isstring(equipment) and (ent:IsPlayer() or I.IsBody(ent)) and ent or nil
    local cat = holder and slotHolding(holder, equipment)
    local r = { ZC.RawForce(ent, equipment, ...) }
    if cat and r[1] then
        if holder:IsPlayer() then
            silent[holder] = true
            quiet(I.TakeOff, holder, cat)
            silent[holder] = nil
        else
            I.BodyClear(holder, cat)
        end
    end
    return unpack(r)
end

-- Z-City's loot menu took a piece off ent (a knocked-out player, a body) for ply (who put it on:
-- adopted above): it leaves ent's slot.
hook.Add("ItemTransfer", "AdvInv_ZCity", function(ply, ent, _, armor)
    if not (IsValid(ent) and isstring(armor)) or not (ent:IsPlayer() or I.IsBody(ent)) then return end
    local cat = slotHolding(ent, armor)
    if not cat then return end
    -- its look and wear go with it (Z-City puts it on the looter as a new piece: the default look,
    -- unworn): those of the item it was
    local kept = ent:IsPlayer() and ent.AdvInvSlotExtra and ent.AdvInvSlotExtra[cat]
        or (ent.AdvInvSlots and ent.AdvInvSlots[cat] and ent.AdvInvSlots[cat].x)
    if IsValid(ply) and ply:IsPlayer() and worn(ply, armor) then
        local s = stateOf(ent, armor, kept)
        applyState(ply, armor, s)
        local lcat = slotHolding(ply, armor)
        if lcat then
            ply.AdvInvSlotExtra = ply.AdvInvSlotExtra or {}
            ply.AdvInvSlotExtra[lcat] = util.TableToJSON(s)
        end
        ply:SyncArmor()
    end
    if ent:IsPlayer() then
        silent[ent] = true
        quiet(I.TakeOff, ent, cat)
        silent[ent] = nil
    else
        I.BodyClear(ent, cat)
    end
end)

-- Standing up, Z-City takes back the rifle hanging from his ragdoll on his sling (hg.FakeUp:
-- ply:PickupWeapon, which asks no PlayerCanPickupWeapon). The inventory's own gun, fallen from his
-- hands when he was knocked out, goes back into its slot (as Z-City gives it back: in his hands), not
-- an ordinary weapon.
local function fakeUp(ply, ...)
    local rag = IsValid(ply) and ply.FakeRagdoll
    local slung = IsValid(rag) and rag.rope_attach
    local item = IsValid(slung) and slung.AdvInvDroppedBy == ply and I.ItemFromEntity(slung) or nil
    local r = { ZC.RawFakeUp(ply, ...) }
    if item and IsValid(slung) and IsValid(ply) and ply:Alive() and slung:GetOwner() == ply then
        local class = slung:GetClass()
        if not I.SlotOfWeaponClass(ply, class) then
            local inHand = ply:GetActiveWeapon() == slung
            ply:StripWeapon(class)
            local ok = I.Equip(ply, item)
            if ok and inHand then ply:SelectWeapon(class) end
            if not ok and not I.Store(ply, item) then I.SpawnItem(item, I.DropPos(ply)) end
        end
    end
    return unpack(r)
end

-- (Z-City's functions kept on hg: Z-City's files loaded again are wrapped again, not our wrappers)
local function install()
    if not ZC.Active() then return end
    if isfunction(hg.FakeUp) then
        if hg.FakeUp ~= hg.AdvInvFakeUp then hg.AdvInvRawFakeUp = hg.FakeUp end
        ZC.RawFakeUp = hg.AdvInvRawFakeUp
        hg.AdvInvFakeUp, hg.FakeUp = fakeUp, fakeUp
    end
    if isfunction(hg.AddArmor) then
        if hg.AddArmor ~= hg.AdvInvAddArmor then hg.AdvInvRawAddArmor = hg.AddArmor end
        ZC.RawAdd = hg.AdvInvRawAddArmor
        hg.AdvInvAddArmor, hg.AddArmor = addArmor, addArmor
    end
    if isfunction(hg.DropArmor) then
        if hg.DropArmor ~= hg.AdvInvDropArmor then hg.AdvInvRawDropArmor = hg.DropArmor end
        ZC.RawDrop = hg.AdvInvRawDropArmor
        hg.AdvInvDropArmor, hg.DropArmor = dropArmor, dropArmor
    end
    if isfunction(hg.DropArmorForce) then
        if hg.DropArmorForce ~= hg.AdvInvDropArmorForce then hg.AdvInvRawDropArmorForce = hg.DropArmorForce end
        ZC.RawForce = hg.AdvInvRawDropArmorForce
        hg.AdvInvDropArmorForce, hg.DropArmorForce = dropArmorForce, dropArmorForce
    end
end
hook.Add("InitPostEntity", "AdvInv_ZCity", install)

---------------------------------------------------------------- Z-City's newer equipment (entities)

--[[
    The worn piece is the entity itself (ent_zcity_equipment_base: parented to its wearer, listed in
    its netvar "zc_equipment"). Put on through the inventory: the entity is made and worn; taken off:
    it is taken off and removed (the item holds it). Worn by Z-City (used, taken from a body with its
    loot menu): the item goes into its slot; taken off by Z-City (its drop menu, a piece replacing
    it, its loot menu on a body or a knocked-out player): the entity is the item now, the slot is
    freed. Its move to a dead player's ragdoll (Unwear/Wear with noChange) is left to Z-City: the
    body gets the item, the ragdoll wears the entity. Each piece's wear (its durability, its plates')
    is kept with the item (item.x) and given back to the entity made when it is worn again.
--]]
local equipBusy = 0

local function equipOfItem(item)
    local class = item and I.IDClass[item.id]
    return class and ZC.EquipOfItem[class]
end

local function equipIn(holder, cat)
    if holder.AdvInvSlots then return equipOfItem(holder.AdvInvSlots[cat]) end
    local class = I.IDClass[holder:GetNW2Int(cat)]
    return class and ZC.EquipOfItem[class]
end

local function equipSlotHolding(holder, class)
    for cat in pairs(I.GearCat) do
        if equipIn(holder, cat) == class then return cat end
    end
end

-- the entity of that class holder itself wears
local function wornBy(holder, class)
    if not holder.GetNetVar then return end
    for _, idx in ipairs(holder:GetNetVar("zc_equipment", {}) or {}) do
        local e = Entity(idx)
        if IsValid(e) and e:GetClass() == class then return e end
    end
end

-- a piece's wear: its durability and its plates' (PlatesLinks: hitbox -> plate table on the entity)
local function equipState(e)
    local s = { d = tonumber(e.Durability), p = {} }
    for _, plate in pairs(istable(e.PlatesLinks) and e.PlatesLinks or {}) do
        local t = isstring(plate) and e[plate]
        if istable(t) and isnumber(t.Durability) then s.p[plate] = t.Durability end
    end
    return s
end

local function applyEquipState(e, x)
    local s = readState(x)
    if isnumber(s.d) then e.Durability = s.d end
    for plate, d in pairs(istable(s.p) and s.p or {}) do
        if isstring(plate) and istable(e[plate]) and isnumber(d) then e[plate].Durability = d end
    end
end

-- the state kept for holder's slot cat (a player's slot, a body's item)
local function slotExtra(holder, cat)
    if holder.AdvInvSlots then
        local it = holder.AdvInvSlots[cat]
        return it and it.x
    end
    return holder.AdvInvSlotExtra and holder.AdvInvSlotExtra[cat]
end

-- holder (a player, a body) wears the piece of its slot cat, made now (with the item's wear)
local function wearEquip(holder, cat, keepLook)
    local class = equipIn(holder, cat)
    if not class or wornBy(holder, class) then return end
    if holder:IsPlayer() and not holder:Alive() then return end
    local e = ents.Create(class)
    if not IsValid(e) then return end
    e.Respawned = true -- (Z-City's Wear would make another one)
    e:SetPos(holder:GetPos())
    e:Spawn()
    applyEquipState(e, slotExtra(holder, cat))
    equipBusy = equipBusy + 1
    quiet(e.Wear, e, holder, keepLook)
    equipBusy = equipBusy - 1
    if wornBy(holder, class) then return end
    SafeRemoveEntity(e)
    if not holder:IsPlayer() then return end
    -- refused meanwhile: the item leaves the slot again
    timer.Simple(0, function()
        if not (IsValid(holder) and equipIn(holder, cat) == class) or wornBy(holder, class) then return end
        local item = I.TakeOff(holder, cat)
        if item and not I.Store(holder, item) then I.SpawnItem(item, I.DropPos(holder)) end
    end)
end

-- holder takes the piece of that class off, and it is removed (the item holds it)
local function removeEquip(holder, class)
    local e = wornBy(holder, class)
    if not e then return end
    equipBusy = equipBusy + 1
    quiet(e.Unwear, e, holder)
    equipBusy = equipBusy - 1
    e:Remove()
end

-- Another worn piece (Z-City's or the inventory's) covers a part this one covers: refused, as
-- Z-City's own CanWear.
function ZC.CanWearEquip(ply, class)
    if adopting[ply] then return true end
    local stored = scripted_ents.GetStored(class)
    local so = stored and stored.t and stored.t.SlotOccupation or {}
    for _, idx in ipairs(ply:GetNetVar("zc_equipment", {}) or {}) do
        local e = Entity(idx)
        if IsValid(e) and istable(e.SlotOccupation) then
            for slot in pairs(so) do
                if isnumber(slot) and e.SlotOccupation[slot] then
                    I.Tell(ply, I.L("jmod_covers", e.PrintName or e:GetClass()))
                    return false
                end
            end
        end
    end
    return true
end

hook.Add("AdvInv_GearEquipped", "AdvInv_ZCityEquip", function(ply, cat)
    if adopting[ply] or not ZC.Active() then return end
    if equipIn(ply, cat) then wearEquip(ply, cat) end
end)

hook.Add("AdvInv_GearTakenOff", "AdvInv_ZCityEquip", function(ply, _, item)
    local class = equipOfItem(item)
    if not class then return end
    -- its wear into the item (at a death the piece may be on Z-City's ragdoll already)
    local rag = ply:GetNWEntity("RagdollDeath")
    local e = wornBy(ply, class) or (ply.AdvInvZCDying and IsValid(rag) and wornBy(rag, class))
    if IsValid(e) then item.x = util.TableToJSON(equipState(e)) end
    if silent[ply] or ply.AdvInvZCDying then return end
    removeEquip(ply, class)
end)

hook.Add("AdvInv_SlotsReset", "AdvInv_ZCityEquip", function(ply)
    for cat in pairs(I.GearCat) do
        local class = equipIn(ply, cat)
        if class then removeEquip(ply, class) end
    end
end)

hook.Add("AdvInv_BodySlotCleared", "AdvInv_ZCityEquip", function(body, _, item)
    local class = equipOfItem(item)
    if class and IsValid(body) then removeEquip(body, class) end
end)

local function adoptEquip(ply, class)
    local id = I.ClassID[ZC.EquipByClass[class] or ""]
    local cat = id and I.Info(id).cat
    if not cat or equipSlotHolding(ply, class) then return end
    -- (the playermodel's own vest or headgear refuses it: it stays Z-City's, the slot as it was)
    if I.HasBuiltInGear and I.HasBuiltInGear(ply, cat) then return end
    if I.SlotID(ply, cat) > 1 then
        local old, contents = I.TakeOff(ply, cat)
        if old then
            if I.KeepContentsThatStay then I.KeepContentsThatStay(ply, contents) end -- (a job's, a loadout's)
            local stored = (contents == nil or #contents == 0) and I.Store(ply, old)
            if not stored then I.SpawnItem(old, I.DropPos(ply), contents) end
        end
    end
    adopting[ply] = true
    quiet(I.Equip, ply, { id = id, r = 0, a = 0 })
    adopting[ply] = nil
end

local function equipWear(self, entUser, keepLook, noChange, ...)
    local r = { ZC.RawEquipWear(self, entUser, keepLook, noChange, ...) }
    local class = IsValid(self) and self:GetClass()
    if equipBusy == 0 and not noChange and class and ZC.EquipByClass[class] and IsValid(entUser)
        and entUser:IsPlayer() and entUser:Alive() and wornBy(entUser, class) then
        adoptEquip(entUser, class)
    end
    return unpack(r)
end

local function equipUnwear(self, entUser, keepLook, noChange, ...)
    -- (only this very entity, worn by entUser, leaves his slot: not another copy of its class)
    local was = IsValid(self) and IsValid(entUser) and wornBy(entUser, self:GetClass()) == self
    -- (a dead player: his death code moves or keeps the item; Z-City's removal of a piece he still
    -- wears, with no ragdoll to move it to, is not a drop)
    if was and entUser:IsPlayer() and not entUser:Alive() then was = false end
    local r = { ZC.RawEquipUnwear(self, entUser, keepLook, noChange, ...) }
    local class = IsValid(self) and self:GetClass()
    if was and equipBusy == 0 and not noChange and class and ZC.EquipByClass[class] and IsValid(entUser) then
        local cat = equipSlotHolding(entUser, class)
        if cat and entUser:IsPlayer() then
            silent[entUser] = true
            quiet(I.TakeOff, entUser, cat)
            silent[entUser] = nil
        elseif cat and I.IsBody(entUser) then
            I.BodyClear(entUser, cat)
        end
    end
    return unpack(r)
end

-- (on the base's stored table: entities made from now on get the wrapped functions)
local function installEquip()
    local stored = scripted_ents.GetStored("ent_zcity_equipment_base")
    local B = stored and stored.t
    if not istable(B) then return end
    if isfunction(B.Wear) then
        if B.Wear ~= B.AdvInvWear then B.AdvInvRawWear = B.Wear end
        ZC.RawEquipWear = B.AdvInvRawWear
        B.AdvInvWear, B.Wear = equipWear, equipWear
    end
    if isfunction(B.Unwear) then
        if B.Unwear ~= B.AdvInvUnwear then B.AdvInvRawUnwear = B.Unwear end
        ZC.RawEquipUnwear = B.AdvInvRawUnwear
        B.AdvInvUnwear, B.Unwear = equipUnwear, equipUnwear
    end
end
hook.Add("InitPostEntity", "AdvInv_ZCityEquip", installEquip)
if ZC.Active() and GAMEMODE then installEquip() end

-- A silent death (a round's restart): Z-City removes the pieces still worn (ItemsRemoved), and its
-- OnRemove takes them off the dead player as if dropped (an error in Z-City there). The inventory's
-- own pieces are taken off quietly first: removed, the items stay in their slots with their wear
-- (worn again at the spawn).
hook.Add("PlayerSilentDeath", "AdvInv_ZCityEquip", function(ply)
    for cat in pairs(I.GearCat) do
        local class = equipIn(ply, cat)
        local e = class and wornBy(ply, class)
        if e then
            ply.AdvInvSlotExtra = ply.AdvInvSlotExtra or {}
            ply.AdvInvSlotExtra[cat] = util.TableToJSON(equipState(e))
            local idx = e:EntIndex()
            local list = ply:GetNetVar("zc_equipment", {})
            table.RemoveByValue(list, idx)
            ply:SetNetVar("zc_equipment", list)
            for _, nv in ipairs({ "zc_equipment_slot", "zc_equipment_by_hitbox" }) do
                local t = ply:GetNetVar(nv, {})
                for k, v in pairs(t) do if v == idx then t[k] = nil end end
                ply:SetNetVar(nv, t)
            end
            e.WearOwner = nil
            e:Remove()
        end
    end
end)

-- (spawns and the armour check below: the pieces are worn again)
ZC.WearEquip, ZC.RemoveEquip, ZC.WornBy, ZC.EquipIn = wearEquip, removeEquip, wornBy, equipIn

-- The live look and wear of ply's worn pieces into their slots (kept with the items): for a save (a
-- disconnect, a restart: worn down, a piece must not come back as new) and a death.
function ZC.RefreshState(ply)
    if not IsValid(ply) then return end
    for cat in pairs(I.GearCat) do
        local key = keyIn(ply, cat)
        local class = not key and equipIn(ply, cat)
        local e = class and wornBy(ply, class)
        if key and worn(ply, key) then
            ply.AdvInvSlotExtra = ply.AdvInvSlotExtra or {}
            ply.AdvInvSlotExtra[cat] = util.TableToJSON(stateOf(ply, key, ply.AdvInvSlotExtra[cat]))
        elseif e then
            ply.AdvInvSlotExtra = ply.AdvInvSlotExtra or {}
            ply.AdvInvSlotExtra[cat] = util.TableToJSON(equipState(e))
        end
    end
end

-- A player leaves. Z-City kills him if he is alive (hg-killniers): his things go as at a death (on
-- the body, or still his and saved). Whatever is still on him then (that hook removed by a server):
-- his newer pieces (entities parented to him) go with him, their wear kept in the items; left in the
-- world, they would be picked up while his saved inventory still holds them. Removed quietly: Z-City's
-- OnRemove would take them off as if dropped (a body made after this gets its own, ZC.SyncBody).
hook.Add("PlayerDisconnected", "AdvInv_ZCityEquip", function(ply)
    if not ZC.Active() then return end
    ZC.RefreshState(ply)
    for cat in pairs(I.GearCat) do
        local class = equipIn(ply, cat)
        local e = class and wornBy(ply, class)
        if e then
            e.WearOwner = nil
            e:Remove()
        end
    end
end)

-- a save: the pieces' live state with the items (as sv_jmod.lua does for JMod's)
local function wrapSerialize()
    local ser = I.Serialize
    if not isfunction(ser) or I.AdvInvZCitySerialize == ser then return end
    I.Serialize = function(ply, ...)
        if ZC.Active() and IsValid(ply) and ply.IsPlayer and ply:IsPlayer() then ZC.RefreshState(ply) end
        return ser(ply, ...)
    end
    I.AdvInvZCitySerialize = I.Serialize
end
wrapSerialize()
hook.Add("InitPostEntity", "AdvInv_ZCitySerialize", wrapSerialize)

-- A dead player's pieces: Z-City moves them to its ragdoll (ItemsTransfered). Those that stay his
-- (advinv_death_drop below 3) are taken off and removed instead (made again at his spawn).
hook.Add("ItemsTransfered", "AdvInv_ZCityEquip", function(ply, ragdoll)
    if (ply.AdvInvZCDeathMode or 3) >= 3 then return end
    for cat in pairs(I.GearCat) do
        local class = equipIn(ply, cat)
        if class then
            removeEquip(ply, class)
            if IsValid(ragdoll) then removeEquip(ragdoll, class) end
        end
    end
end)
hook.Add("HomigradRun", "AdvInv_ZCity", install)
if ZC.Active() and GAMEMODE then install() end -- (this file loaded again)

---------------------------------------------------------------- death

--[[
    Called by sv_death.lua's DoPlayerDeath. -> true: the body is made in PostPlayerDeath, on the
    ragdoll Z-City makes in its own DoPlayerDeath (the order of these hooks is not fixed).
      - the weapon in the hands falls as Z-City drops it (into the body's hand): if Z-City's own
        death hook ran first, it fell already. Either way it is the item now (sv_inventory.lua);
      - the inventory's other weapons are taken away now, before Z-City hides the player's weapons
        in its body (its PostPlayerDeath): their rounds and attachments stay in their slots, and
        the body gets them as items.
--]]
function I.ZCityDeath(ply)
    if not ZC.Active() then return false end
    ply.AdvInvZCDeathTick = engine.TickCount()
    -- the pieces' look and wear into their slots now: Z-City empties the dead player's (hg.RenewInv)
    -- before or after the body is made (PostPlayerDeath, either order), and the newer pieces he keeps
    -- are removed (made again at his spawn)
    ZC.RefreshState(ply)
    -- (JMod's corpse would replace Z-City's ragdoll, the body: held off, sv_jmod.lua)
    if I.JModBridge and I.JModBridge.HoldForLaterBody then I.JModBridge.HoldForLaterBody(ply) end
    -- (advinv_death_drop below 2: the weapons stay his, the one Z-City dropped from his hands too)
    local mode = GetConVar("advinv_death_drop"):GetInt()
    if hook.Run("AdvInv_DeathDrop", ply) == false then mode = 0 end
    local falls = mode >= 2
    ply.AdvInvZCDeathMode = mode -- (what stays his: below 3 his gear, ItemsTransfered below)
    local held = ply:GetActiveWeapon()
    if falls and IsValid(held) and I.SlotOfWeaponClass(ply, held:GetClass()) then hook.Run("PlayerDropWeapon", ply) end
    for _, cat in ipairs(I.WeaponCat) do
        local class = I.SlotInfo(ply, cat).weaponClass
        if class then
            if IsValid(ply:GetWeapon(class)) then
                ply:StripWeapon(class)
            else
                I.WeaponFellAtDeath(ply, cat, not falls)
            end
        end
    end
    return true
end

-- Z-City's armour on a body: the pieces the body holds as items (Z-City draws them, its loot
-- menu sees them), with their look.
-- late: once Z-City's own death hooks have all run (a tick later): its newer equipment is checked
-- too (the pieces Z-City moved to its ragdoll; one it didn't is made on it, the dead player's own
-- copy removed)
function ZC.SyncBody(body, late, ply)
    if not (IsValid(body) and body.AdvInvSlots and body.SetNetVar) then return end
    if late then
        for cat, item in pairs(body.AdvInvSlots) do
            local class = I.GearCat[cat] and ZC.EquipOfItem[I.IDClass[item.id] or ""]
            if class and not ZC.WornBy(body, class) then
                if IsValid(ply) then ZC.RemoveEquip(ply, class) end
                ZC.WearEquip(body, cat, true)
            end
        end
    end
    local armors = table.Copy(istable(body.armors) and body.armors or body:GetNetVar("Armor", {}) or {})
    local changed = false
    for cat, item in pairs(body.AdvInvSlots) do
        local key = I.GearCat[cat] and keyOfItem(item)
        if key then
            local plc = ZC.Placement[key]
            if armors[plc] ~= key then
                armors[plc] = key
                changed = true
            end
            local s = readState(item.x)
            if isstring(s.m) and s.m ~= "" and body:GetNWString("ArmorMaterials" .. key, "") == "" then
                body:SetNWString("ArmorMaterials" .. key, s.m)
            end
            if isnumber(s.s) and body:GetNWInt("ArmorSkins" .. key, 0) == 0 then body:SetNWInt("ArmorSkins" .. key, s.s) end
        end
    end
    if changed then
        body:SetNetVar("Armor", armors)
        body.armors = body:GetNetVar("Armor", armors)
    end
end

hook.Add("PostPlayerDeath", "AdvInv_ZCity", function(ply)
    local tick = ply.AdvInvZCDeathTick
    ply.AdvInvZCDeathTick = nil
    if tick ~= engine.TickCount() then return end -- (a silent death, a round's restart: no body)
    local rag = ply:GetNWEntity("RagdollDeath")
    ply.AdvInvZCDying = true
    local body = quiet(I.MakeBody, ply, nil, IsValid(rag) and rag or nil)
    ply.AdvInvZCDying = nil
    -- no body of ours (his things stay his, or nothing to leave): what JMod's corpse would have had
    -- goes to Z-City's ragdoll all the same (sv_jmod.lua)
    if ply.AdvInvJModOnly then
        if IsValid(rag) and I.JModBridge and I.JModBridge.LeaveOnBody then quiet(I.JModBridge.LeaveOnBody, ply, rag) end
        ply.AdvInvJModOnly = nil
    end
    -- (a body of our own, Z-City made none: the inventory draws the armour on it)
    if not (IsValid(body) and body == rag) then return end
    ZC.SyncBody(body)
    timer.Simple(0, function() ZC.SyncBody(body, true, ply) end) -- (after Z-City's own transfer, whichever ran first)
end)

-- Z-City moves a dead player's things to its body (inventory, then armour). What the inventory
-- keeps of them is not moved twice: pieces still in his slots (advinv_death_drop below 3: they
-- stay his) and the munitions (boxes, on the body or still his).
hook.Add("ItemsTransfered", "AdvInv_ZCity", function(ply, ragdoll)
    if not (IsValid(ply) and IsValid(ragdoll)) then return end
    if istable(ply.armors) then
        for cat in pairs(I.GearCat) do
            local key = keyIn(ply, cat)
            if key and worn(ply, key) then ply.armors[ZC.Placement[key]] = nil end
        end
    end
    local inv = ragdoll.inventory
    if istable(inv) and istable(inv.Ammo) and ply.AdvInvAmmoTypes then
        for id in pairs(table.Copy(inv.Ammo)) do
            local name = game.GetAmmoName(tonumber(id) or -1)
            if name and ply.AdvInvAmmoTypes[string.lower(name)] then inv.Ammo[id] = nil end
        end
        ragdoll:SetNetVar("Inventory", inv)
    end
end)

-- A body's piece taken (the inventory's body window): off Z-City's body too.
hook.Add("AdvInv_BodySlotCleared", "AdvInv_ZCity", function(body, _, item)
    local key = keyOfItem(item)
    if not (key and IsValid(body) and body.SetNetVar and worn(body, key)) then return end
    local armors = table.Copy(body.armors)
    armors[ZC.Placement[key]] = nil
    body:SetNetVar("Armor", armors)
    body.armors = body:GetNetVar("Armor", armors)
end)

---------------------------------------------------------------- spawns and rounds

-- A silent death (a round's restart, an admin's slay): no DoPlayerDeath, but Z-City's
-- PostPlayerDeath still drops and hides every weapon of the player. The inventory's weapons are
-- taken away first: they stay in their slots (given back at the spawn, or reset with the round).
hook.Add("PlayerSilentDeath", "AdvInv_ZCity", function(ply)
    if not ZC.Active() then return end
    for _, cat in ipairs(I.WeaponCat) do
        local class = I.SlotInfo(ply, cat).weaponClass
        if class and IsValid(ply:GetWeapon(class)) then ply:StripWeapon(class) end
    end
end)

-- A new life (not standing up: I.SpawnKeepsLife). Z-City empties its armour at a spawn: the
-- inventory's pieces are put on again. The inventory's weapons are given back here: the zcity
-- gamemode runs no PlayerLoadout, and elsewhere Z-City's own PlayerLoadout hook (its hands) may stop
-- the inventory's one (sv_inventory.lua). Never to an arrested player.
hook.Add("PlayerSpawn", "AdvInv_ZCity", function(ply)
    if not ZC.Active() or I.SpawnKeepsLife(ply) then return end
    timer.Simple(0, function()
        if not (IsValid(ply) and ply:Alive()) then return end
        if not (ply.isArrested and ply:isArrested()) then I.GiveWeapons(ply) end
        for cat in pairs(I.GearCat) do
            if keyIn(ply, cat) then
                wear(ply, cat)
                keepState(ply, cat)
            elseif ZC.EquipIn(ply, cat) then
                ZC.WearEquip(ply, cat)
            end
        end
    end)
end)

-- Z-City's classes set a player's armour without its functions (ply.armors = { ... }): the
-- inventory's pieces no longer worn are put on again, or, where a class piece is (never dropped),
-- go into the containers (wear above).
timer.Create("AdvInv_ZCityArmour", 1, 0, function()
    if not ZC.Active() then return end
    for _, ply in ipairs(player.GetAll()) do
        if ply:Alive() and not ply.AdvInvZCDying then
            for cat in pairs(I.GearCat) do
                local key = keyIn(ply, cat)
                if key and not worn(ply, key) then
                    wear(ply, cat)
                elseif not key and ZC.EquipIn(ply, cat) then
                    ZC.WearEquip(ply, cat) -- (removed by Z-City at a silent death...)
                end
            end
        end
    end
end)

-- A round starts: Z-City kills everyone silently and spawns them again, then gives its loadouts.
hook.Add("ZB_PreRoundStart", "AdvInv_ZCity", function()
    if not roundReset:GetBool() then return end
    for _, ply in ipairs(player.GetAll()) do ply.AdvInvResetNextSpawn = true end
end)

---------------------------------------------------------------- weapons

-- A weapon taken with Z-City's loot menu (from a body, a crate, a knocked-out player): Z-City
-- asks PlayerCanPickupWeapon with the weapon marked IsSpawned = false, init = false (sv_generic.lua
-- calls this first). Taken from a knocked-out player's inventory slot, it leaves that slot.
-- -> true when it went into ply's inventory
function I.ZCityLootTake(ply, wep)
    if not (ZC.Active() and IsValid(wep)) then return false end
    if wep.AdvInvLootTaken then return true end -- (taken already: another of these hooks asked again)
    if IsValid(wep:GetOwner()) then return false end
    local class = wep:GetClass()
    local from = wep.AdvInvDroppedBy
    -- (standing up, Z-City picks up again the rifle slung on his ragdoll, dropped when he fell)
    local sling = wep.sling == true and from == ply
    if not (sling or (wep.IsSpawned == false and wep.init == false)) then return false end
    if IsValid(from) and from ~= ply and from:IsPlayer() then
        -- (only the drop of this tick: Z-City's menu took it out of his hands just now)
        local cat = I.SlotOfWeaponClass(from, class)
        local f = cat and from.AdvInvFell and from.AdvInvFell[cat]
        if f and f.wep == wep and f.tick == engine.TickCount() and not IsValid(from:GetWeapon(class)) then
            wep.AdvInvExtra = from.AdvInvSlotExtra and from.AdvInvSlotExtra[cat]
            I.ReleaseSlot(from, cat)
        end
    end
    if not I.ItemFromEntity(wep) then return false end
    ply.AdvInvUseDelay = nil -- (this take is Z-City's, not a second press of Use)
    I.Use(ply, wep)
    local taken = not IsValid(wep) or (wep.IsMarkedForDeletion and wep:IsMarkedForDeletion()) or false
    if taken and IsValid(wep) then wep.AdvInvLootTaken = true end
    return taken
end

-- Z-City's own PlayerCanPickupWeapon hooks run in no fixed order with the inventory's, and its
-- "homigrad-weapons" may drop the looter's weapon and take the looted one as an ordinary weapon:
-- they ask the inventory first (a weapon taken with Z-City's loot menu, a slung rifle at stand-up).
ZC.PickupWrapped = ZC.PickupWrapped or setmetatable({}, { __mode = "k" })
local function wrapPickupHooks()
    if not ZC.Active() then return end
    local t = hook.GetTable().PlayerCanPickupWeapon
    for _, name in ipairs({ "homigrad-weapons", "CanPickup" }) do
        local f = t and t[name]
        if isfunction(f) and not ZC.PickupWrapped[f] then
            local w = function(ply, wep, ...)
                if I.ZCityLootTake(ply, wep) then return false end
                return f(ply, wep, ...)
            end
            ZC.PickupWrapped[w] = true
            hook.Add("PlayerCanPickupWeapon", name, w)
        end
    end
end
hook.Add("InitPostEntity", "AdvInv_ZCityPickup", function() timer.Simple(0, wrapPickupHooks) end)
if ZC.Active() and GAMEMODE then wrapPickupHooks() end

---------------------------------------------------------------- coop: carried to the next map

--[[
    Z-City's coop mode saves each player who reaches the end of a map (weapons, munitions, armour)
    and gives them back on the next map. The inventory goes with them: saved when Z-City saves the
    player, unless a character system saves inventories (AdvInv_OwnerID); its record's name is written
    into Z-City's own save of him, so the two always go together (a crash between Z-City's file and
    the database can't pair an old one with a new one). Saved, his inventory is emptied: Z-City kills
    him at once and gives him nothing else on that map (possessing an NPC must not bring it back,
    or it would also come back on the next map). Loaded when Z-City gives his things back; Z-City
    then gives back only what the inventory doesn't hold (weapons in its slots, munitions it has
    boxes of, its armour items are not given twice). Z-City forgets its save when the mode changes:
    so do these.
--]]

local function hasBoxes(ply, ammo)
    local l = string.lower(tostring(ammo))
    for _, cont in ipairs(I.PLAYER_CONTAINERS) do
        for _, it in ipairs(I.Get(ply, cont)) do
            local info = I.Info(it.id, it.c)
            if info.isBox and isstring(info.ammo) and string.lower(info.ammo) == l then return true end
        end
    end
    return false
end

local function coopSave(ply, ...)
    local C = hg.CoopPersistence
    local r = { C.AdvInvRawSave(ply, ...) }
    if not (IsValid(ply) and ply:IsPlayer()) or I.GetOwnerID(ply) ~= nil then return unpack(r) end
    local sid = ply:SteamID()
    local data = istable(C.PendingSave) and C.PendingSave[sid]
    if not istable(data) then return unpack(r) end
    local key = "zcity_coop:" .. sid .. ":" .. os.time() .. "_" .. math.random(1000, 9999)
    quiet(I.SQLRequest, "DELETE FROM " .. I.TABLE .. " WHERE OwnerID LIKE " .. SQLStr("zcity_coop:" .. sid .. ":%"))
    quiet(I.Save, ply, key)
    data.AdvInvRecord = key
    quiet(I.Clear, ply)
    ply.AdvInvResetNextSpawn = true
    return unpack(r)
end

local function coopRestore(ply, ...)
    local C = hg.CoopPersistence
    local sid = IsValid(ply) and ply:IsPlayer() and ply:SteamID()
    local data = sid and istable(C.LoadedData) and C.LoadedData[sid]
    if not istable(data) then return C.AdvInvRawRestore(ply, ...) end
    local key = isstring(data.AdvInvRecord) and data.AdvInvRecord or nil
    if key and I.GetOwnerID(ply) == nil and I.Record(key) then quiet(I.Load, ply, key) end
    local f = table.Copy(data)
    f.Weapons, f.Ammo, f.Armor = {}, {}, {}
    for class, v in pairs(data.Weapons or {}) do
        if not I.SlotOfWeaponClass(ply, class) then f.Weapons[class] = v end
    end
    for name, n in pairs(data.Ammo or {}) do
        if not hasBoxes(ply, name) then f.Ammo[name] = n end
    end
    for plc, key in pairs(data.Armor or {}) do
        if not slotHolding(ply, key) then f.Armor[plc] = key end
    end
    C.LoadedData[sid] = f
    local r = { pcall(C.AdvInvRawRestore, ply, ...) }
    if C.LoadedData and C.LoadedData[sid] == f then C.LoadedData[sid] = data end
    if not r[1] then error(r[2], 0) end
    return unpack(r, 2)
end

local function coopClear(...)
    local C = hg.CoopPersistence
    local r = { C.AdvInvRawClear(...) }
    quiet(I.SQLRequest, "DELETE FROM " .. I.TABLE .. " WHERE OwnerID LIKE 'zcity_coop:%'")
    return unpack(r)
end

local function wrapCoop()
    local C = istable(hg) and hg.CoopPersistence
    if not istable(C) then return end
    if isfunction(C.SavePlayerData) then
        if C.SavePlayerData ~= C.AdvInvSave then C.AdvInvRawSave = C.SavePlayerData end
        C.AdvInvSave, C.SavePlayerData = coopSave, coopSave
    end
    if isfunction(C.RestorePlayerData) then
        if C.RestorePlayerData ~= C.AdvInvRestore then C.AdvInvRawRestore = C.RestorePlayerData end
        C.AdvInvRestore, C.RestorePlayerData = coopRestore, coopRestore
    end
    if isfunction(C.ClearSavedData) then
        if C.ClearSavedData ~= C.AdvInvClear then C.AdvInvRawClear = C.ClearSavedData end
        C.AdvInvClear, C.ClearSavedData = coopClear, coopClear
    end
end
hook.Add("InitPostEntity", "AdvInv_ZCityCoop", function() timer.Simple(0, wrapCoop) end)
if ZC.Active() and GAMEMODE then wrapCoop() end

-- A gun's attachments (its rounds are the item's own), a medicine's charges: kept with the item.
for k = #I.WeaponDataAdapters, 1, -1 do
    if I.WeaponDataAdapters[k].advinvZCity then table.remove(I.WeaponDataAdapters, k) end
end
table.insert(I.WeaponDataAdapters, 1, {
    advinvZCity = true,
    match = function(w) return w.ishgweapon == true end,
    save = function(w)
        local a = (w.GetNetVar and w:GetNetVar("attachments")) or w.attachments
        return istable(a) and next(a) ~= nil and util.TableToJSON(a) or nil
    end,
    load = function(w, s)
        local a = util.JSONToTable(s)
        if not istable(a) then return end
        w.attachments = a
        if w.SetNetVar then w:SetNetVar("attachments", a) end
    end,
})
table.insert(I.WeaponDataAdapters, 2, {
    advinvZCity = true,
    match = function(w) return istable(w.modeValuesdef) and isfunction(w.GetInfo) and isfunction(w.SetInfo) end,
    save = function(w)
        local v = w:GetInfo()
        return istable(v) and util.TableToJSON(v) or nil
    end,
    load = function(w, s)
        local v = util.JSONToTable(s)
        if istable(v) then w:SetInfo(v) end
    end,
})
