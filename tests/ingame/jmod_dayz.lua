--[[
    AIS x JMod + JMOD DayZ Equipment (Workshop 1919689921 + 3657459629), in the real engine (GLuaTest,
    dedicated test server). Run: supermarket/tools devkit/gmodtest.py test jmod_dayz
    Skipped when JMod and its DayZ pack aren't mounted on the server.
--]]
local I = AdvInv
local VEST, HIP = "Assault Vest", "Hip Pack Black" -- (an inventory piece; a piece only JMod has: pelvis)

-- (not in Z-City's own gamemode: its rounds kill and respawn the bots in the middle of a test; with
-- Z-City's systems in DarkRP these cases run on its death path)
local function have()
    return istable(JMod) and istable(JMod.DayZArmorTable) and I.JModActive == true and I.JModBridge ~= nil
        and not (I.ZC and I.ZC.Gamemode())
end
local function JB() return I.JModBridge end

local function testBot(name)
    for _, p in ipairs(player.GetBots()) do
        if p:Nick() == name then
            if not p:Alive() then p:Spawn() end
            return p
        end
    end
    return player.CreateNextBot(name)
end
local function strip(p)
    for cat in pairs(I.GearCat) do
        if cat ~= "Uniform" and I.SlotID(p, cat) > 1 then I.TakeOff(p, cat) end
    end
end
local function entry(p, name)
    for id, e in pairs(p.EZarmor and p.EZarmor.items or {}) do
        if istable(e) and e.name == name then return id, e end
    end
end
local function item(name, x) return { id = I.ClassID[JB().ByName[name]], r = 0, a = 0, x = x } end
local function count(class)
    local n = 0
    for _, e in ipairs(ents.FindByClass(class)) do if not e.AdvInvJModGone then n = n + 1 end end
    return n
end
local function clearWorld()
    for _, name in ipairs({ VEST, HIP }) do
        for _, e in ipairs(ents.FindByClass(JMod.ArmorTable[name].ent)) do e:Remove() end
    end
    for _, e in ipairs(ents.FindByClass("ent_jack_gmod_ezcorpse")) do e:Remove() end
    for body in pairs(I.Bodies or {}) do if IsValid(body) then body:Remove() end end
end
-- the colour JMod's own entity gives a piece (its clr, else white)
local function ownColour(info) return istable(info.clr) and info.clr.r or 255 end

--[[
    A death with JMod's corpses on or off and an inventory mode, then the checks (async).
    keep: advinv_death_drop 1 (gear stays his) else 3 (everything on the body)
--]]
local function deathCase(stay, keep, check)
    return function()
        -- (GLuaTest gives the case's function its expect and done: the check made outside gets them too)
        setfenv(check, getfenv(1))
        local qol = JMod.Config.QoL
        local oldStay, oldMode = qol.JModCorpseStayTime, GetConVar("advinv_death_drop"):GetInt()
        local function restore()
            qol.JModCorpseStayTime = oldStay
            RunConsoleCommand("advinv_death_drop", tostring(oldMode))
        end
        qol.JModCorpseStayTime = stay
        RunConsoleCommand("advinv_death_drop", keep and "1" or "3")
        local b = testBot("ais_bot1")
        clearWorld()
        timer.Simple(0.3, function() -- (the convar is set on the next frame)
            if not b:Alive() then b:Spawn() end
            strip(b)
            I.Equip(b, item(VEST))
            JMod.EZ_Equip_Armor(b, HIP)
            local _, e = entry(b, VEST)
            e.dur = 33
            b:Kill()
            timer.Simple(0.5, function()
                local ok, err = pcall(check, b, restore)
                if not ok then restore() error(err) end
            end)
        end)
    end
end

-- the vest item: where it is and its durability
local function vestItem(b)
    for body in pairs(I.Bodies or {}) do
        local it = IsValid(body) and body.AdvInvSlots and body.AdvInvSlots.Vest
        if it and I.IDClass[it.id] == JB().ByName[VEST] then
            local x = util.JSONToTable(it.x or "") or {}
            return body, x.d
        end
    end
end

return {
    groupName = "AIS x JMod DayZ",
    cases = {
        {
            name = "Every DayZ piece with an inventory slot is an item",
            when = have,
            func = function()
                local pieces, items = 0, 0
                for name, info in pairs(JMod.DayZArmorTable) do
                    pieces = pieces + 1
                    local class = JB().ByName[name]
                    if class then
                        items = items + 1
                        expect(I.ClassID[class]).to.exist()
                        expect(scripted_ents.GetStored(class).t.ItemMaterial).to.equal(isstring(info.mat) and info.mat ~= "" and info.mat or nil)
                    end
                end
                expect(pieces).to.beGreaterThan(200)
                expect(items).to.beGreaterThan(180)
            end,
        },
        {
            name = "Every DayZ piece: worn by JMod at its own colour, its state kept off and on, storage, ground item",
            when = have,
            func = function()
                local b = testBot("ais_bot1")
                local failures = {}
                local function fail(name, why) failures[#failures + 1] = name .. ": " .. why end
                for name, info in SortedPairs(JMod.DayZArmorTable) do
                    local class = JB().ByName[name]
                    if class then
                        strip(b)
                        local t = scripted_ents.GetStored(class).t
                        local ok, why = I.Equip(b, item(name))
                        local id, e = entry(b, name)
                        if not ok then fail(name, "refused " .. tostring(why))
                        elseif not e then fail(name, "JMod doesn't wear it")
                        else
                            if not (e.col and e.col.r == ownColour(info)) then fail(name, "colour " .. tostring(e.col and e.col.r)) end
                            e.dur = math.floor((e.dur or 0) * 0.5)
                            local dur = e.dur
                            local it = I.TakeOff(b, t.AdvInvCategory)
                            if entry(b, name) then fail(name, "JMod still wears it") end
                            local x = it and util.JSONToTable(it.x or "")
                            if not (x and x.d == dur) then fail(name, "state lost: " .. tostring(it and it.x)) end
                            local ok2 = it and I.Equip(b, it)
                            local id2, e2 = entry(b, name)
                            if not (ok2 and e2 and e2.dur == dur and id2 == id) then fail(name, "put on again: state lost") end
                            if (tonumber(info.storage) or 0) > 0 and not ((tonumber(t.MaxLoad) or 0) > 0) then fail(name, "no storage") end
                        end
                        local g = I.SpawnItem(item(name), b:GetPos() + Vector(0, 0, 200))
                        if IsValid(g) then g:Remove() else fail(name, "no ground item") end
                    end
                end
                strip(b)
                expect(table.concat(failures, " | ")).to.equal("")
            end,
        },
        {
            name = "A fixed-colour piece saved grey (before 29/11) is worn at its own colour",
            when = have,
            func = function()
                local b = testBot("ais_bot1")
                strip(b)
                I.Equip(b, item("Boonie Hat blue", util.TableToJSON({ d = 7, k = { 128, 128, 128 } })))
                local _, e = entry(b, "Boonie Hat blue")
                expect(e).to.exist()
                expect(e.col.r).to.equal(255)
                expect(e.dur).to.equal(7)
                strip(b)
            end,
        },
        {
            name = "JMod's own Use (its entity) puts the piece in the inventory slot",
            when = have,
            async = true,
            timeout = 3,
            func = function()
                local b = testBot("ais_bot1")
                strip(b)
                local ent = ents.Create(JMod.DayZArmorTable["Boonie Hat dpm"].ent)
                ent:SetPos(b:GetPos() + Vector(0, 0, 90))
                ent:Spawn()
                timer.Simple(0.2, function()
                    JMod.EZ_Equip_Armor(b, ent)
                    expect(I.IDClass[b:GetNW2Int("Helmet")]).to.equal(JB().ByName["Boonie Hat dpm"])
                    expect(entry(b, "Boonie Hat dpm")).to.exist()
                    local _, e = entry(b, "Boonie Hat dpm")
                    expect(e.col.r).to.equal(255)
                    strip(b)
                    done()
                end)
            end,
        },
        {
            name = "Death, JMod default (no corpse), body: the vest item on the body, JMod forgets its own pieces",
            when = have,
            async = true,
            timeout = 5,
            func = deathCase(0, false, function(b, restore)
                local body, dur = vestItem(b)
                expect(IsValid(body)).to.beTrue()
                expect(dur).to.equal(33)
                expect(count(JMod.ArmorTable[VEST].ent)).to.equal(0)
                expect(count(JMod.ArmorTable[HIP].ent)).to.equal(0)
                expect(#ents.FindByClass("ent_jack_gmod_ezcorpse")).to.equal(0)
                restore()
                clearWorld()
                done()
            end),
        },
        {
            name = "Death, JMod corpses on, body: ours instead, the JMod-only piece on it, nothing twice",
            when = have,
            async = true,
            timeout = 5,
            func = deathCase(60, false, function(b, restore)
                local body, dur = vestItem(b)
                expect(IsValid(body)).to.beTrue()
                expect(dur).to.equal(33)
                expect(count(JMod.ArmorTable[VEST].ent)).to.equal(0)
                expect(count(JMod.ArmorTable[HIP].ent)).to.equal(1)
                local hip = ents.FindByClass(JMod.ArmorTable[HIP].ent)[1]
                local weld = constraint.FindConstraint(hip, "Weld")
                expect(weld ~= nil and (weld.Ent1 == body or weld.Ent2 == body)).to.beTrue()
                expect(#ents.FindByClass("ent_jack_gmod_ezcorpse")).to.equal(0)
                restore()
                clearWorld()
                done()
            end),
        },
        {
            name = "Death, JMod corpses on, gear kept: its corpse (Z-City's ragdoll with Z-City) has only its own piece, the vest worn again at the spawn",
            when = have,
            async = true,
            timeout = 6,
            func = deathCase(60, true, function(b, restore)
                expect(vestItem(b)).to.beNil()
                expect(I.IDClass[b:GetNW2Int("Vest")]).to.equal(JB().ByName[VEST])
                expect(count(JMod.ArmorTable[VEST].ent)).to.equal(0)
                expect(count(JMod.ArmorTable[HIP].ent)).to.equal(1)
                -- with Z-City its ragdoll is the corpse (JMod's would remove it): the piece on it
                local zcity = I.ZC and I.ZC.Active()
                expect(#ents.FindByClass("ent_jack_gmod_ezcorpse")).to.equal(zcity and 0 or 1)
                if zcity then
                    local hip = ents.FindByClass(JMod.ArmorTable[HIP].ent)[1]
                    local weld = constraint.FindConstraint(hip, "Weld")
                    local rag = b:GetNWEntity("RagdollDeath")
                    expect(IsValid(rag)).to.beTrue()
                    expect(weld ~= nil and (weld.Ent1 == rag or weld.Ent2 == rag)).to.beTrue()
                end
                restore()
                b:Spawn()
                timer.Simple(1.6, function() -- (JB.Reconcile, 1 s after the spawn)
                    local _, e = entry(b, VEST)
                    expect(e).to.exist()
                    expect(e.dur).to.equal(33)
                    expect(entry(b, HIP)).to.beNil()
                    strip(b)
                    -- (not in the same tick: JMod's armour entity errors when removed before its 0.01 s timer)
                    timer.Simple(0.2, function()
                        clearWorld()
                        done()
                    end)
                end)
            end),
        },
    },
}
