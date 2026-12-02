--[[
    Crunchy's Ultimate Item Pickups (Workshop 2690914262), when installed. Its entities:
      - health, armour, food and medicine (115): Use takes them into the pockets, like the HL2 health
        kit; used from the inventory, each one runs its own Use (sv_use.lua, Consumables entity = true):
        its amounts, limits, overheal and sounds as Crunchy made them. One that does nothing (health
        already full) stays an item;
      - its crafting ingredients (herbs, gunpowder, chem fluid): items too. Dropped onto each other they
        combine as before;
      - its ammunition piles, cases and resupply crates are not items: the rounds they give become ammo
        boxes (sv_crunchy.lua); its loot crates stay in the world.
    The list (sh_crunchy_data.lua) is generated from the addon by tools/crunchy_items.py. Nothing is
    registered without the addon.
--]]
local I = AdvInv

I.CRUNCHY_CATEGORY = "Crunchy's Ultimate Pickups"

local function register()
    if I.CrunchyActive or not istable(I.CrunchyItems) then return end
    for class, d in pairs(I.CrunchyItems) do
        if scripted_ents.GetStored(class) then
            I.CrunchyActive = true
            -- (its name from the entity: its PrintName)
            if I.PickupWhitelist[class] == nil then I.PickupWhitelist[class] = { model = d[1], mass = d[2] } end
            if d[3] and I.Consumables[class] == nil then I.Consumables[class] = { entity = true } end
        end
    end
end
hook.Add("Initialize", "AdvInv_Crunchy", register)
hook.Add("AdvInv_RegisterItems", "AdvInv_Crunchy", register) -- (its Initialize hook stopped by another addon's)
