--[[
    Z-City, client side (sh_zcity.lua says what the bridge does).
    - Knocked down (Z-City's "fake" ragdoll: the player is not drawn, his ragdoll is), his worn gear
      goes onto the ragdoll, and back onto him when he stands up. Seen from inside his own ragdoll
      (first person), what is worn on his head is not drawn around the camera.
    - Z-City draws the weapons of its own base on the body (holstered) and in the hands: the
      inventory doesn't draw them a second time.
    - Z-City's Q menu (radial) gets "Inventory" and the key that opens it (its servers keep the
      spawn menu, where that key is set, to admins).
--]]
local I = AdvInv
local ZC = I.ZC

-- what is drawn of ply now: his Z-City ragdoll while he is knocked down, else himself
local function drawnBody(ply)
    if not ply:Alive() then return ply end
    local rag = isfunction(hg.GetCurrentCharacter) and hg.GetCurrentCharacter(ply)
    if not (IsValid(rag) and rag ~= ply) then rag = ply:GetNWEntity("FakeRagdoll") end
    return (IsValid(rag) and rag:IsRagdoll()) and rag or ply
end

-- (players' gear is listed by UserID, bodies' by the body itself: cl_death.lua)
hook.Add("Think", "AdvInv_ZCityGear", function()
    if not (ZC.Active() and AdvInv.mountedGear) then return end
    for uid, gears in pairs(AdvInv.mountedGear) do
        local ply = isnumber(uid) and Player(uid)
        if IsValid(ply) then
            local target = drawnBody(ply)
            -- (Z-City draws the player's own armour on that ragdoll: sh_zcity.lua ZC.Draws)
            if target ~= ply then target.advinvZCPlayer = ply end
            for _, g in pairs(gears) do
                local parent = IsValid(g) and g:GetParent()
                if parent and parent ~= target and (parent == ply or g.advinvZCOwner == ply) then
                    g.advinvZCOwner = ply
                    AdvInv.MountGearModel(g, target, g.advinvBaseAttach or g.advinvAttach, g.advinvBodyFit, g.advinvClass)
                end
            end
        end
    end
end)

-- On the local player's own ragdoll, seen through its eyes: no helmet, mask or goggles around the
-- camera (Z-City hides its own head pieces the same way).
function AdvInv.GearHiddenOn(g, owner)
    if not ZC.Active() then return false end
    local lp = LocalPlayer()
    if not (IsValid(lp) and IsValid(owner) and owner ~= lp and g.advinvZCOwner == lp) then return false end
    if lp:ShouldDrawLocalPlayer() then return false end
    local bone = g.advinvAttach and g.advinvAttach.bone
    if bone then return string.find(bone, "Head", 1, true) ~= nil or string.find(bone, "Neck", 1, true) ~= nil end
    -- (bonemerged: by its slot)
    local t = g.advinvClass and AdvInv.ClassTable and AdvInv.ClassTable(g.advinvClass)
    local cat = t and t.AdvInvCategory
    return cat == "Helmet" or cat == "Gasmask" or cat == "NVGs" or cat == "Radio"
end

-- Z-City draws the weapons of its own base that a player holds (sh_worldmodel.lua: hg.RenderWeapons).
-- (only through its render override: a player it doesn't draw yet has his carried by the inventory)
function I.WeaponDrawnElsewhere(owner, class)
    if not (ZC.Active() and IsValid(owner) and owner.GetWeapon) then return false end
    local w = owner:GetWeapon(class)
    return IsValid(w) and w.ishgweapon == true and ZC.Renders(owner)
end

hook.Add("radialOptions", "AdvInv_ZCity", function()
    if not (istable(hg) and istable(hg.radialOptions)) then return end
    local lp = LocalPlayer()
    if not (IsValid(lp) and lp:Alive()) or hook.Run("AdvInv_CanOpen", lp) == false then return end
    hg.radialOptions[#hg.radialOptions + 1] = { function() if I.OpenInventory then I.OpenInventory() end end, I.L("options_title") }
    hg.radialOptions[#hg.radialOptions + 1] = { function() RunConsoleCommand("advinv_keys") end, I.L("options_key") }
end)
