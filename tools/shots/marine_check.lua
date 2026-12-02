-- In-game check of the Fallout 4 marine extension's bent pieces (dev tool, not shipped): three bots in
-- the helmet, chest piece, arm and leg guards (a citizen and G-Man in the male cut, Alyx in the female
-- one), an AR2 carried on the back, a pistol in its holster. Shots from the front and from behind; then
-- the citizen takes another playermodel (a job change) and is shot again: his pieces must be bent for the
-- new body (cl_gear.lua applyBoneFit); then a bot's inventory window (the paper doll, slot icons).
-- Prints, for each bent piece, the playermodel its fit was read for, and each piece's icon frame.
-- Bots only: the host's own inventory (his save) is not touched. The shots go through VIEW (a CalcView
-- hook): with another addon's CalcView in the game they show the player's view; then place the camera
-- for tools/shots/capture.lua instead (SHOT_VIEW, rendered off-screen).
--   python devkit/gmodclient.py start --gamemode darkrp --maxplayers 6
--   python devkit/gmodclient.py scene ../../advanced-inventory/tools/shots/marine_check.lua
--   python devkit/gmodclient.py errors
--@serveur
local I = AdvInv
local C = I.ClassID
local host = player.GetHumans()[1] or player.GetBots()[1]
if not IsValid(host) then return { ok = false, err = "no player" } end
if not C["advinv_milou_fo4mca_m_chest"] then return { ok = false, err = "marine extension not loaded" } end
local BODIES = {
    { "models/player/group01/male_07.mdl", "m" },
    { "models/player/gman_high.mdl", "m" },
    { "models/player/alyx.mdl", "f" },
}
local fwd = host:GetForward()
fwd.z = 0
fwd:Normalize()
local right = fwd:Angle():Right()
local bots = {}
for k, b in ipairs(BODIES) do
    local name = "ais_marine" .. k
    local p
    for _, q in ipairs(player.GetBots()) do if q:Nick() == name then p = q end end
    p = p or player.CreateNextBot(name)
    if not IsValid(p) then return { ok = false, err = "no bot slot (start with --maxplayers 6)" } end
    if not p:Alive() then p:Spawn() end
    I.SetDefaults(p)
    p:SetModel(b[1])
    for _, piece in ipairs({ "helmet", "chest", "arms", "legs" }) do
        local cls = "advinv_milou_fo4mca_" .. b[2] .. "_" .. piece
        local t = scripted_ents.Get(cls)
        local ok, why = I.Equip(p, { id = C[cls], a = t and t.Armor or 0 }, {})
        if ok ~= true then return { ok = false, err = cls .. ": " .. tostring(why) } end
    end
    -- (registered items where the weapons are, as in a game with AIS's HL2 items; generic otherwise)
    I.Equip(p, { id = I.ItemForWeapon("weapon_ar2") or I.GENERIC_WEAPON, c = "weapon_ar2", r = 30 })
    I.Equip(p, { id = I.ItemForWeapon("weapon_pistol") or I.GENERIC_WEAPON, c = "weapon_pistol", r = 18 })
    p:SelectWeapon("weapon_pistol") -- (the AR2 carried: back carry for the two others)
    if k > 1 then I.RequestCarryMode(p, "PrimaryWep", "sling_down") end
    p:SetPos(host:GetPos() + fwd * 130 + right * ((k - 2) * 50))
    p:SetEyeAngles((-fwd):Angle())
    bots[k] = p
end
-- a job change 8 s later: the citizen becomes Kleiner
timer.Simple(8, function() if IsValid(bots[1]) then bots[1]:SetModel("models/player/kleiner.mdl") end end)
return { ok = true, bots = #bots }
--@client
local done = ASYNC(45)
local I = AdvInv
HUD(false)
local out = {}
local bots = {}
for _, p in ipairs(player.GetBots()) do
    if string.find(p:Nick(), "^ais_marine") then bots[#bots + 1] = p end
end
if #bots == 0 then return done(nil, "no bots") end
local center = Vector(0, 0, 0)
for _, b in ipairs(bots) do center = center + b:GetPos() end
center = center / #bots
local fwd = LocalPlayer():GetForward()
fwd.z = 0
fwd:Normalize()

local function shoot(side, name, cb) -- side 1: from the host's side (their fronts), -1: from behind them
    local pos = center - fwd * (side * 170) + Vector(0, 0, 50)
    VIEW(pos, ((center + Vector(0, 0, 38)) - pos):Angle(), 55)
    SHOT(name, cb)
end
local function fits(tag)
    for _, b in ipairs(bots) do
        for cat, g in pairs((I.mountedGear or {})[b:UserID()] or {}) do
            if IsValid(g) and g.advinvBoneFitCallback then
                out[#out + 1] = string.format("%s %s %s: bent for %s, wears %s%s", tag, b:Nick(), cat,
                    tostring(g.advinvBoneFitModel), b:GetModel(),
                    g.advinvBoneFitModel == b:GetModel() and "" or "  <-- NOT FOLLOWED")
            end
        end
    end
end
local function icons()
    for _, cut in ipairs({ "m", "f" }) do
        for _, piece in ipairs({ "helmet", "chest", "arms", "legs" }) do
            local cls = "advinv_milou_fo4mca_" .. cut .. "_" .. piece
            local f = I.WornIconFrame and I.WornIconFrame(cls)
            out[#out + 1] = string.format("icon %s: %s", cls,
                f and string.format("half %.1f x %.1f", f.halfW, f.halfH) or tostring(I.WornIconWhy))
        end
    end
end

FRAMES(60, function()
    fits("before")
    shoot(1, "marine_front", function()
        shoot(-1, "marine_back", function()
            timer.Simple(9, function() -- (after the server's model change)
                fits("after")
                shoot(1, "marine_after_change", function()
                    VIEW(nil)
                    icons()
                    I.OpenPlyInvPanel(bots[2], "admin")
                    SHOT("marine_inventory", function()
                        if IsValid(I.adminPanel) then I.adminPanel:Remove() end
                        HUD(true)
                        done({ ok = true, lines = out })
                    end)
                end)
            end)
        end)
    end)
end)
