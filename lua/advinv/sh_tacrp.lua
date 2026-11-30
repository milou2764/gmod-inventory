--[[
    TacRP (Tactical RP Weapons and its packs: ExoOps, Scavenger's Spoils...), when installed. Its weapons
    are generic items like any other (sh_generic.lua reads their ammunition and magazine from SWEP.Ammo
    and SWEP.ClipSize, their slot from their type and menu slot); here, shared:
      - its throwables are grenade items like the others (sh_grenades.lua): each quick grenade with a
        weapon of its own and an ammunition type no other grenade uses (flashbang, smoke, gas, thermite,
        breaching charge, healing grenade). Its frag grenade uses the game's "Grenade": that one stays the
        Half-Life 2 grenade's (a grenade item; TacRP's quick-throw throws it all the same). C4 has no
        weapon to put in the hands: its charges stay ammunition boxes;
      - its weapons drawn on the body: the inventory draws the ones in its slots (carried, holstered),
        TacRP's own holster models are not drawn for those (no gun drawn twice).
    Server side: sv_tacrp.lua.
--]]
local I = AdvInv

-- its riot shield isn't slung like a gun: no carry modes, upright and flat on the back (TacRP's own
-- holster carries it so)
I.CarryWeapons = I.CarryWeapons or {}
if I.CarryWeapons.tacrp_riot_shield == nil then I.CarryWeapons.tacrp_riot_shield = false end
I.Config.UprightOnBack = I.Config.UprightOnBack or {}
if I.Config.UprightOnBack.tacrp_riot_shield == nil then I.Config.UprightOnBack.tacrp_riot_shield = true end

I.WeaponCategory = I.WeaponCategory or {}
if I.WeaponCategory.tacrp_c4_detonator == nil then I.WeaponCategory.tacrp_c4_detonator = "SecondaryWep" end
-- its first aid kit is a tool, like the game's and JMod's medkits: not an inventory weapon
if I.WeaponBlacklist and I.WeaponBlacklist.tacrp_medkit == nil then I.WeaponBlacklist.tacrp_medkit = true end

local function register()
    if not (TacRP and istable(TacRP.QuickNades)) then return end
    for _, q in pairs(TacRP.QuickNades) do
        local class, ammo = istable(q) and q.GrenadeWep, istable(q) and q.Ammo
        -- (its frag grenade's "grenade" is never its own: the HL2 grenade's, or Z-City's grenade
        -- weapon's where Z-City takes it, sh_zcity.lua)
        if isstring(class) and isstring(ammo) and ammo ~= "" and string.lower(ammo) ~= "grenade"
            and not q.Singleton and not q.AdminOnly
            and I.Grenades[class] == nil and weapons.GetStored(class) and game.GetAmmoID(ammo) ~= -1
            and not I.GrenadeOfAmmo(ammo) then
            I.Grenades[class] = ammo
        end
    end
end

hook.Add("InitPostEntity", "AdvInv_TacRPGrenades", register)
if TacRP then register() end -- Lua refresh

if CLIENT then
    -- Its grenade menu shows while a key is held with one of its weapons in hand (the key of +grenade2,
    -- H when that command has no key; +reload with the knives' grenade attachments). When the inventory
    -- has the same key, a tap opens the inventory and a hold the menu (cl_inventory.lua).
    local MENU_KEY = {
        [IN_GRENADE1] = { "+grenade1", "GRENADE1_Backup" },
        [IN_GRENADE2] = { "+grenade2", "GRENADE2_Backup" },
        [IN_RELOAD] = { "+reload" },
    }
    hook.Add("AdvInv_KeyUsedOnHold", "AdvInv_TacRP", function(key)
        local lp = LocalPlayer()
        local w = IsValid(lp) and lp:GetActiveWeapon()
        if not (IsValid(w) and w.ArcticTacRP and istable(TacRP) and istable(TacRP.ConVars)) then return end
        local menu = TacRP.ConVars["nademenu"]
        if not (menu and menu:GetBool() and w.IsQuickNadeAllowed and w:IsQuickNadeAllowed()) then return end
        local cmd = MENU_KEY[w.GrenadeMenuKey]
        if not cmd then return end
        if input.LookupBinding(cmd[1]) then
            local bound = input.LookupKeyBinding(key)
            if isstring(bound) and string.lower(string.Trim(bound)) == cmd[1] then return true end
        elseif cmd[2] and TacRP[cmd[2]] == key then
            return true
        end
    end)

    -- TacRP keeps the weapons to draw on the body in ply.TacRP_Holster (its PostPlayerDraw hook): the
    -- ones in the inventory's slots are the inventory's to draw
    hook.Add("PrePlayerDraw", "AdvInv_TacRPHolster", function(ply)
        local h = ply.TacRP_Holster
        if not istable(h) then return end
        for k, wep in pairs(h) do
            if IsValid(wep) then
                local class = wep:GetClass()
                for _, cat in ipairs(I.WeaponCat or {}) do
                    if ply:GetNWString(cat .. "Class", "") == class then
                        h[k] = nil -- (TacRP removes its model of it)
                        break
                    end
                end
            end
        end
    end)
end
