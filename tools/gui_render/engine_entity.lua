--[[
    engine.lua, continued: entities (clientside models, the local player, weapons), their networked
    vars, bodygroups and bones (HOST.model_info: from the .mdl, posed as the game draws it), drawing
    (HOST.draw_model, inside cam.Start3D), and the libraries around them (ents, player, util, file, team).
--]]
local H = HOST
ents = ents or {}
local function newmeta(name, parent)
    local m = FindMetaTable(name) or {}
    m.MetaName = name
    m.__engine = true
    m.__index = function(t, k)
        local v = rawget(m, k)
        if v ~= nil then return v end
        local tab = rawget(t, "__tab")
        if tab and tab[k] ~= nil then return tab[k] end
        if parent then return FindMetaTable(parent)[k] end
    end
    RegisterMetaTable(name, m)
    return m
end
local E = newmeta("Entity")
local PL = newmeta("Player", "Entity")
local WP = newmeta("Weapon", "Entity")
newmeta("NPC", "Entity")
newmeta("Vehicle", "Entity")
newmeta("PhysObj")
newmeta("CTakeDamageInfo")
newmeta("CUserCmd")
newmeta("CMoveData")
newmeta("CEffectData")
newmeta("IMaterial")
newmeta("ITexture")
newmeta("bf_read")
newmeta("CSoundPatch")
newmeta("CLuaParticle")
newmeta("Stack")

NULL = setmetatable({ __null = true, __tab = {} }, { __index = function(t, k)
    if k == "IsValid" then return function() return false end end
    return function() end
end, __tostring = function() return "[NULL Entity]" end })

local entities, nextid = {}, 1
local function newent(meta, model)
    local e = setmetatable({ __tab = {}, __id = nextid, model = model or "", pos = Vector(0, 0, 0), ang = Angle(0, 0, 0),
        bg = {}, skin = 0, nw = {}, sub = {}, color = { 255, 255, 255, 255 }, scale = 1, effects = 0, callbacks = {},
        valid = true }, meta)
    nextid = nextid + 1
    entities[#entities + 1] = e
    return e
end
ENGINE_NEWENT = newent
E.__tostring = function(e) return "Entity [" .. e.__id .. "][" .. tostring(e.class or "class C_BaseFlex") .. "]" end
PL.__tostring = function(e) return "Player [" .. e.__id .. "][" .. tostring(e.nick) .. "]" end
WP.__tostring = function(e) return "Weapon [" .. e.__id .. "][" .. tostring(e.class) .. "]" end

function E:IsValid() return self.valid end
function E:Remove() self.valid = false for k, f in pairs(self.__onremove or {}) do pcall(f, self) end end
function E:CallOnRemove(name, f, ...) local a = { ... } self.__onremove = self.__onremove or {} self.__onremove[name] = function(e) f(e, unpack(a)) end end
function E:RemoveCallOnRemove(name) if self.__onremove then self.__onremove[name] = nil end end
function E:GetTable() return self.__tab end
function E:EntIndex() return self.__id end
function E:GetClass() return self.class or "class C_BaseFlex" end
function E:IsPlayer() return false end
function E:IsNPC() return false end
function E:IsWeapon() return false end
function E:IsVehicle() return false end
function E:IsWorld() return false end
function E:IsRagdoll() return self.class == "prop_ragdoll" end
function E:IsScripted() return false end
function E:IsDormant() return false end
function E:IsEffectActive(f) return bit.band(self.effects, f) ~= 0 end
function E:AddEffects(f) self.effects = bit.bor(self.effects, f) end
function E:RemoveEffects(f) self.effects = bit.band(self.effects, bit.bnot(f)) end
function E:GetEffects() return self.effects end
function E:SetModel(m) if m ~= self.model then self.model = m or "" self.__bones = nil self.__info = nil end end
function E:GetModel() return self.model end
function E:SetModelName(m) self:SetModel(m) end
local function info(e)
    if not e.__info then
        local inf = H.model_info(e.model)
        if inf and not inf.rest then
            inf.rest, inf.restinv = {}, {}
            for k, f in ipairs(inf.restflat) do -- (row by row)
                local m = Matrix({ { f[1], f[2], f[3], f[4] }, { f[5], f[6], f[7], f[8] }, { f[9], f[10], f[11], f[12] }, { 0, 0, 0, 1 } })
                inf.rest[k] = m
                inf.restinv[k] = m:GetInverse() or Matrix()
            end
            for k, v in ipairs(inf.parents) do inf.parents[k] = v end
        end
        e.__info = inf or { names = {}, parents = {}, bodyparts = {}, sequences = {}, rest = {}, restinv = {} }
    end
    return e.__info
end
function E:SetBodygroup(k, v) self.bg[k] = v end
function E:GetBodygroup(k) return self.bg[k] or 0 end
function E:SetBodyGroups(s) for k = 1, #s do self.bg[k - 1] = tonumber(s:sub(k, k), 36) or 0 end end
function E:GetNumBodyGroups() return #info(self).bodyparts end
function E:GetBodygroupCount(k) local b = info(self).bodyparts[k + 1] return b and b.count or 0 end
function E:GetBodygroupName(k) local b = info(self).bodyparts[k + 1] return b and b.name or "" end
function E:FindBodygroupByName(n) for k, b in ipairs(info(self).bodyparts) do if b.name == n then return k - 1 end end return -1 end
function E:GetBodyGroups()
    local t = {}
    for k, b in ipairs(info(self).bodyparts) do
        local sub = {}
        for j, s in ipairs(b.submodels or {}) do sub[j - 1] = s end
        t[k] = { id = k - 1, name = b.name, num = b.count, submodels = sub }
    end
    return t
end
function E:SetSkin(s) self.skin = s or 0 end
function E:GetSkin() return self.skin end
function E:SkinCount() return info(self).skins or 1 end
function E:SetSubMaterial(i, m) if i == nil then self.sub = {} else self.sub[i] = m end end
function E:GetSubMaterial(i) return self.sub[i] or "" end
function E:SetMaterial(m) self.mat = m end
function E:GetMaterial() return self.mat or "" end
function E:GetMaterials() return info(self).materials or {} end
function E:SetColor(c) self.color = { c.r, c.g, c.b, c.a or 255 } end
function E:GetColor() local c = self.color return Color(c[1], c[2], c[3], c[4]) end
function E:GetColor4Part() local c = self.color or { 255, 255, 255, 255 } return c[1], c[2], c[3], c[4] end
function E:SetColor4Part(r, g, b, a) self.color = { r, g, b, a or 255 } end
function E:SetRenderMode() end
function E:SetPos(v) self.pos = Vector(v) self.__bones = nil end
function E:GetPos() return Vector(self.pos) end
function E:SetAngles(a) self.ang = Angle(a) self.__bones = nil end
function E:GetAngles() return Angle(self.ang) end
function E:SetRenderOrigin(v) self.rorigin = v and Vector(v) or nil self.__bones = nil end
function E:SetRenderAngles(a) self.rangles = a and Angle(a) or nil self.__bones = nil end
function E:GetRenderOrigin() return self.rorigin end
function E:GetRenderAngles() return self.rangles end
function E:SetModelScale(s) self.scale = s or 1 self.__bones = nil end
function E:GetModelScale() return self.scale end
function E:EnableMatrix(name, m) if name == "RenderMultiply" then self.rmul = Matrix(m) end end
function E:DisableMatrix(name) if name == "RenderMultiply" then self.rmul = nil end end
function E:SetNoDraw(b) self.nodraw = b end
function E:GetNoDraw() return self.nodraw end
function E:DrawShadow() end
function E:SetIK() end
function E:SetLOD() end
function E:SetupBones() self.__bones = nil end
function E:InvalidateBoneCache() self.__bones = nil end
function E:SetParent(p, att) self.parent = p end
function E:SetLocalPos(v) self.lpos = Vector(v) end
function E:SetLocalAngles(a) self.lang = Angle(a) end
function E:GetLocalPos() return self.lpos or Vector(0, 0, 0) end
function E:GetLocalAngles() return self.lang or Angle(0, 0, 0) end
function E:FollowBone(p) self.parent = p end
function E:SetMoveParent(p) self.parent = p end
function E:GetParent() return self.parent or NULL end
function E:GetChildren() local t = {} for _, e in ipairs(entities) do if e.valid and e.parent == self then t[#t + 1] = e end end return t end
function E:GetOwner() return self.owner or NULL end
function E:SetOwner(o) self.owner = o end
function E:GetNoCollideWithTeammates() return false end
function E:SetMoveType() end
function E:GetMoveType() return 0 end
function E:SetSolid() end
function E:SetCollisionGroup() end
function E:PhysicsInit() end
function E:GetPhysicsObject() return NULL end
function E:Spawn() end
function E:Activate() end
function E:SetNWEntity(k, v) self.nw[k] = v end
for _, t in ipairs({ "Int", "Float", "Bool", "String", "Entity", "Vector", "Angle", "VarProxy" }) do
    local def = (t == "Int" or t == "Float") and 0 or t == "Bool" and false or t == "String" and "" or nil
    E["SetNW" .. t] = function(e, k, v) e.nw[k] = v end
    E["SetNW2" .. t] = function(e, k, v) e.nw[k] = v end
    E["GetNW" .. t] = function(e, k, d) local v = e.nw[k] if v == nil then if d ~= nil then return d end if t == "Entity" then return NULL end return def end return v end
    E["GetNW2" .. t] = E["GetNW" .. t]
end
function E:GetNetworkedInt(k, d) return self:GetNWInt(k, d) end
function E:GetNWVarTable() return self.nw end
function E:SetNetworkedVar() end
function E:GetNetVar(k, d) local v = self.nw[k] if v == nil then return d end return v end
function E:SetNetVar(k, v) self.nw[k] = v end
function E:GetDTInt() return 0 end
function E:EmitSound() end
function E:StopSound() end
function E:SetEyeTarget(v) self.eyetarget = v end
function E:GetFlexNum() return 0 end
function E:SetFlexWeight() end
function E:SetFlexScale() end
function E:GetFlexIDByName() return nil end
function E:LookupAttachment() return 0 end
function E:GetAttachment() return nil end
function E:GetAttachments() return {} end
function E:OBBMins() local b = info(self).bounds return b and Vector(b[1], b[2], b[3]) or Vector(-16, -16, 0) end
function E:OBBMaxs() local b = info(self).bounds return b and Vector(b[4], b[5], b[6]) or Vector(16, 16, 72) end
function E:OBBCenter() return (self:OBBMins() + self:OBBMaxs()) * 0.5 end
function E:GetModelBounds() return self:OBBMins(), self:OBBMaxs() end
function E:GetRenderBounds() return self:OBBMins(), self:OBBMaxs() end
function E:GetModelRenderBounds() return self:OBBMins(), self:OBBMaxs() end
function E:SetRenderBounds() end
function E:WorldSpaceCenter() return self.pos + self:OBBCenter() end
function E:LocalToWorld(v) local m = Matrix() m:SetTranslation(self.pos) m:Rotate(self.ang) return m * v end
function E:WorldToLocal(v) local m = Matrix() m:SetTranslation(self.pos) m:Rotate(self.ang) return m:GetInverse() * v end
function E:LocalToWorldAngles(a) local _, r = LocalToWorld(Vector(0, 0, 0), a, self.pos, self.ang) return r end
function E:GetForward() return self.ang:Forward() end
function E:GetRight() return self.ang:Right() end
function E:GetUp() return self.ang:Up() end
function E:EyePos() return self.pos + Vector(0, 0, 64) end
function E:EyeAngles() return Angle(self.ang) end
function E:GetVelocity() return Vector(0, 0, 0) end
function E:Health() return self.health or 100 end
function E:GetMaxHealth() return 100 end
function E:WaterLevel() return 0 end
function E:OnGround() return true end
function E:IsOnGround() return true end
function E:Crouching() return false end
function E:GetCycle() return self.cycle or 0 end
function E:SetCycle(c) self.cycle = c self.__bones = nil end
function E:SetPlaybackRate() end
function E:FrameAdvance() end
function E:GetSequence() return self.seq or 0 end
function E:ResetSequence(s) if type(s) == "string" then s = self:LookupSequence(s) end self.seq = s self.__bones = nil end
function E:SetSequence(s) self:ResetSequence(s) end
function E:ResetSequenceInfo() end
function E:SequenceDuration() return 1 end
function E:LookupSequence(name)
    for k, s in ipairs(info(self).sequences) do if s:lower() == tostring(name):lower() then return k - 1, 1 end end
    return -1, 0
end
function E:GetSequenceName(i) return info(self).sequences[(i or 0) + 1] or "" end
function E:GetSequenceList() local t = {} for k, s in ipairs(info(self).sequences) do t[k - 1] = s end return t end
function E:GetSequenceActivity() return -1 end
function E:SelectWeightedSequence(act)
    local want = ACT_NAMES[act]
    for k, a in ipairs(info(self).activities or {}) do if want and a == want then return k - 1 end end
    return -1
end
function E:SetPoseParameter() end
function E:GetPoseParameter() return 0 end
function E:GetNumPoseParameters() return 0 end
function E:ClearPoseParameters() end
function E:InvalidateBoneCache() self.__bones = nil end
function E:AddCallback(name, f)
    self.callbacks[name] = self.callbacks[name] or {}
    table.insert(self.callbacks[name], f)
    return #self.callbacks[name]
end
function E:RemoveCallback(name, id) if self.callbacks[name] then self.callbacks[name][id] = nil end end
function E:GetCallbacks(name) return self.callbacks[name] or {} end
function E:DestroyShadow() end
function E:CreateShadow() end
function E:SetLightingOriginEntity() end
function E:SetHitboxSet() end

-- bones: the model's pose as the game draws it (HOST: anim0), in the entity's place, a bonemerged one
-- on its parent's bones of the same name; then its BuildBonePositions callbacks
function E:LookupBone(name) for k, n in ipairs(info(self).names) do if n == name then return k - 1 end end return nil end
function E:GetBoneCount() return #info(self).names end
function E:GetBoneName(b) return info(self).names[(b or 0) + 1] or "__INVALIDBONE__" end
function E:GetBoneParent(b) local p = info(self).parents[(b or 0) + 1] return p or -1 end
-- (GMod's Lua keeps the render origin and angles in m_RenderOrigin / m_RenderAngles: extensions/client/entity.lua)
local function origin(e) return rawget(e, "m_RenderOrigin") or e.rorigin or e.pos end
local function angles(e) return rawget(e, "m_RenderAngles") or e.rangles or e.ang end
local function placeMatrix(e)
    local m = Matrix()
    m:SetTranslation(origin(e))
    m:Rotate(angles(e))
    if e.scale and e.scale ~= 1 then m:Scale(Vector(e.scale, e.scale, e.scale)) end
    return m
end
local building = {}
-- (the bones are built again when what places them changed: render origin and angles, scale, sequence, the
-- parent's own placement for a bonemerged one)
local function placekey(e, depth)
    local o, a = origin(e), angles(e)
    local k = table.concat({ o.x, o.y, o.z, a.p, a.y, a.r, e.scale or 1, tostring(e.seq), tostring(e.cycle),
        e.rmul and table.concat({ e.rmul:Unpack() }, ",") or "", e.model }, ",")
    if (depth or 0) < 4 and IsValid(e.parent) and bit.band(e.effects, EF_BONEMERGE) ~= 0 then
        k = k .. "|" .. placekey(e.parent, (depth or 0) + 1)
    end
    return k
end
local function setup(e)
    if e.__bones and (building[e] or e.__bonekey == placekey(e)) then return e.__bones end
    if building[e] then return {} end
    building[e] = true
    local inf = info(e)
    local rest, restinv = inf.rest, inf.restinv
    -- (posed by its sequence when it has one: a frame of it, by the cycle)
    if e.seq and e.seq >= 0 and inf.sequences[e.seq + 1] then
        local key = e.seq .. "|" .. math.floor((e.cycle or 0) * 1000)
        inf.poses = inf.poses or {}
        local p = inf.poses[key]
        if p == nil then
            local flat = H.pose(e.model, inf.sequences[e.seq + 1], e.cycle or 0)
            if flat then
                p = { rest = {}, restinv = {} }
                for k, f in ipairs(flat) do
                    local m = Matrix({ { f[1], f[2], f[3], f[4] }, { f[5], f[6], f[7], f[8] }, { f[9], f[10], f[11], f[12] }, { 0, 0, 0, 1 } })
                    p.rest[k], p.restinv[k] = m, m:GetInverse() or Matrix()
                end
            else
                p = false
            end
            inf.poses[key] = p
        end
        if p then rest, restinv = p.rest, p.restinv end
    end
    local bones = {}
    local par = IsValid(e.parent) and e.parent or nil
    local merge = par and bit.band(e.effects, EF_BONEMERGE) ~= 0
    local pb = merge and setup(par) or nil
    local place = placeMatrix(e)
    for k, n in ipairs(inf.names) do
        local rest = rest[k]
        local m
        if merge and par then
            local pk = par:LookupBone(n)
            if pk and pb[pk + 1] then m = Matrix(pb[pk + 1]) end
        end
        if not m then
            local pi = inf.parents[k]
            if pi and pi >= 0 and bones[pi + 1] then
                m = bones[pi + 1] * (restinv[pi + 1] * rest)
            elseif merge and par then
                m = placeMatrix(par) * rest
            else
                m = place * rest
            end
        end
        bones[k] = m
    end
    e.__bones = bones
    e.__bonekey = placekey(e)
    -- (what a BuildBonePositions callback sets with SetBoneMatrix)
    for _, f in pairs(e.callbacks.BuildBonePositions or {}) do
        local ok, err = xpcall(f, debug.traceback, e, #bones)
        if not ok then ErrorNoHalt(err) end
    end
    building[e] = nil
    return bones
end
function E:GetBoneMatrix(b)
    local bones = setup(self)
    local m = bones[(b or 0) + 1]
    return m and Matrix(m) or nil
end
function E:SetBoneMatrix(b, m) local bones = setup(self) if bones[b + 1] then bones[b + 1] = Matrix(m) end end
function E:GetBonePosition(b)
    local m = self:GetBoneMatrix(b)
    if not m then return self.pos, self.ang end
    return m:GetTranslation(), m:GetAngles()
end
function E:ManipulateBonePosition() end
function E:ManipulateBoneAngles() end
function E:ManipulateBoneScale() end
function E:GetManipulateBoneScale() return Vector(1, 1, 1) end
function E:GetManipulateBonePosition() return Vector(0, 0, 0) end
function E:GetManipulateBoneAngles() return Angle(0, 0, 0) end
function E:HasBoneManipulations() return false end
function E:GetHitBoxBone() return nil end
function E:GetHitBoxCount() return 0 end
function E:GetHitboxSetCount() return 0 end
function E:TranslateBoneToPhysBone() return 0 end
function E:GetPhysicsObjectCount() return 0 end

function E:DrawModel()
    if not ENGINE_IN3D() or self.model == "" then return end
    local bones = setup(self)
    local flat = {}
    for _, m in ipairs(bones) do for i = 1, 3 do for j = 1, 4 do flat[#flat + 1] = m.m[i][j] end end end
    local r, g, b, a = ENGINE_COLORMOD()
    local hidden = {}
    for k, v in pairs(self.sub) do if v and v ~= "" then hidden[#hidden + 1] = k end end
    local rm = self.rmul and self.rmul:ToTable() or nil
    H.draw_model(self.model, self.bg, self.skin or 0, hidden, flat, r, g, b, a, rm and { unpack(rm[1]), unpack(rm[2]), unpack(rm[3]) } or nil)
    self.__bones = nil
end
E.DrawModelEx = E.DrawModel

function ClientsideModel(model, group)
    local e = newent(E, model)
    e.class = "class C_BaseFlex"
    return e
end
ClientsideRagdoll = ClientsideModel
function ClientsideScene() return NULL end
function Entity(i) for _, e in ipairs(entities) do if e.__id == i then return e end end return NULL end
function ents.GetAll() local t = {} for _, e in ipairs(entities) do if e.valid then t[#t + 1] = e end end return t end
function ents.GetByIndex(i) return Entity(i) end
function ents.FindByClass(c) local t = {} for _, e in ipairs(entities) do if e.valid and e.class == c then t[#t + 1] = e end end return t end
function ents.FindInSphere() return {} end
function ents.FindInBox() return {} end
function ents.FindByModel() return {} end
function ents.CreateClientProp(m) local e = ClientsideModel(m) e.class = "prop_physics" return e end
function ents.CreateClientside(c) local e = newent(E) e.class = c return e end
function ents.Iterator() return ipairs(ents.GetAll()) end

-- ---------------------------------------------------------------- players and weapons
local players = {}
function ENGINE_PLAYER(nick, model)
    local p = newent(PL, model)
    p.nick, p.class, p.weapons, p.ammo, p.darkrp = nick, "player", {}, {}, {}
    players[#players + 1] = p
    return p
end
function PL:IsPlayer() return true end
function PL:Nick() return self.nick end
PL.Name, PL.GetName = PL.Nick, PL.Nick
function PL:SteamID() return "STEAM_0:0:1" end
function PL:SteamID64() return "76561197960265730" end
function PL:AccountID() return 1 end
function PL:UniqueID() return 1 end
function PL:UserID() return self.__id end
function PL:IsBot() return false end
function PL:IsAdmin() return true end
function PL:IsSuperAdmin() return true end
function PL:IsUserGroup() return false end
function PL:GetUserGroup() return "user" end
function PL:Alive() return true end
function PL:Team() return 1 end
function PL:Armor() return self.armor or 0 end
function PL:Frags() return 0 end
function PL:Deaths() return 0 end
function PL:Ping() return 0 end
function PL:InVehicle() return false end
function PL:GetVehicle() return NULL end
function PL:KeyDown() return false end
function PL:KeyDownLast() return false end
function PL:KeyPressed() return false end
function PL:GetActiveWeapon() return self.active or NULL end
function PL:GetWeapons() return self.weapons end
function PL:GetWeapon(c) for _, w in ipairs(self.weapons) do if w.class == c then return w end end return NULL end
function PL:HasWeapon(c) return IsValid(self:GetWeapon(c)) end
function PL:GetAmmoCount(t) return self.ammo[t] or 0 end
function PL:GetAmmo() return self.ammo end
function PL:GetViewModel() return NULL end
function PL:GetHands() return NULL end
function PL:ShouldDrawLocalPlayer() return true end
function PL:GetObserverMode() return OBS_MODE_NONE end
function PL:GetObserverTarget() return NULL end
function PL:GetRagdollEntity() return NULL end
function PL:GetWalkSpeed() return 160 end
function PL:GetRunSpeed() return 240 end
function PL:GetJumpPower() return 200 end
function PL:GetCrouchedWalkSpeed() return 0.3 end
function PL:GetPlayerColor() return Vector(0.24, 0.34, 0.41) end
function PL:GetWeaponColor() return Vector(0.3, 1.8, 2.1) end
function PL:GetEyeTrace() return { Hit = false, HitPos = Vector(0, 0, 0), Entity = NULL, HitNormal = Vector(0, 0, 1) } end
function PL:GetEyeTraceNoCursor() return self:GetEyeTrace() end
function PL:GetAimVector() return Vector(1, 0, 0) end
function PL:GetShootPos() return self:EyePos() end
function PL:GetFOV() return 75 end
function PL:IsTyping() return false end
function PL:IsSpeaking() return false end
function PL:IsMuted() return false end
function PL:IsListenServerHost() return true end
function PL:ChatPrint(s) H.log("[chat] " .. tostring(s)) end
function PL:PrintMessage(_, s) H.log("[msg] " .. tostring(s)) end
function PL:ConCommand() end
function PL:GetInfo() return "" end
function PL:GetInfoNum(_, d) return d or 0 end
function PL:getDarkRPVar(k) return self.darkrp[k] end
function PL:getJobTable() return { name = "Citizen", command = "citizen" } end
function PL:GetPData(_, d) return d end
function PL:SetPData() end
function PL:IsFrozen() return false end
function PL:IsDrivingEntity() return false end
function PL:LastHitGroup() return 0 end
function PL:GetHull() return Vector(-16, -16, 0), Vector(16, 16, 72) end
function PL:GetViewOffset() return Vector(0, 0, 64) end
function PL:GetStepSize() return 18 end
function PL:GetMaxSpeed() return 240 end
function PL:AnimRestartGesture() end
function PL:AnimResetGestureSlot() end
function PL:SetAnimation() end
function PL:GetPreferredCarryAngles() return nil end
function PL:IsSprinting() return false end
function PL:IsWalking() return false end
function ENGINE_WEAPON(owner, class, model)
    local w = newent(WP, model)
    w.class, w.owner = class, owner
    table.insert(owner.weapons, w)
    return w
end
function WP:IsWeapon() return true end
function WP:GetPrintName() return self.printname or self.class end
function WP:Clip1() return self.clip1 or 0 end
function WP:Clip2() return self.clip2 or -1 end
function WP:GetMaxClip1() return 30 end
function WP:GetMaxClip2() return -1 end
function WP:GetPrimaryAmmoType() return 1 end
function WP:GetSecondaryAmmoType() return -1 end
function WP:GetHoldType() return self.holdtype or "ar2" end
function WP:GetWeaponWorldModel() return self.model end
function WP:GetWeaponViewModel() return self.model end
function WP:GetSlot() return self.slot or 2 end
function WP:GetSlotPos() return 0 end
function WP:IsCarriedByLocalPlayer() return true end
function WP:HasAmmo() return true end
function WP:IsScripted() return true end
function WP:GetActivity() return 0 end

local LOCAL = NULL
function ENGINE_SETLOCAL(p) LOCAL = p end
function LocalPlayer() return LOCAL end
player = player or {}
function player.GetAll() return players end
function player.GetHumans() return players end
function player.GetBots() return {} end
function player.GetCount() return #players end
function player.GetBySteamID() return nil end
function player.GetBySteamID64() return nil end
function player.GetByID(i) return Entity(i) end
function player.Iterator() return ipairs(players) end

-- ---------------------------------------------------------------- util, file, team
util = util or {}
setmetatable(util, { __index = function() return function() end end })
function util.IsValidModel(m) return H.model_exists(m or "") end
function util.IsValidProp(m) return H.model_exists(m or "") end
function util.IsValidRagdoll(m) return H.model_exists(m or "") end
function util.IsModelLoaded() return true end
function util.PrecacheModel() end
function util.PrecacheSound() end
function util.AddNetworkString() end
function util.NetworkStringToID() return 1 end
function util.TableToJSON(t, pretty) return H.tojson(t, pretty and true or false) end
function util.JSONToTable(s) return H.fromjson(s) end
-- (binary data stays in Lua: it crosses to the host as base64 text only)
local B64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local function b64enc(s)
    local out = {}
    for i = 1, #s, 3 do
        local a, b, c = s:byte(i, i + 2)
        local n = a * 65536 + (b or 0) * 256 + (c or 0)
        local c1, c2 = math.floor(n / 262144) % 64, math.floor(n / 4096) % 64
        local c3, c4 = math.floor(n / 64) % 64, n % 64
        out[#out + 1] = B64:sub(c1 + 1, c1 + 1) .. B64:sub(c2 + 1, c2 + 1) .. (b and B64:sub(c3 + 1, c3 + 1) or "=") .. (c and B64:sub(c4 + 1, c4 + 1) or "=")
    end
    return table.concat(out)
end
function util.Base64Encode(s) return b64enc(s) end
function util.Base64Decode(s) return H.b64d(s) end
function util.Decompress(s) if not s or s == "" then return nil end return H.decompress(b64enc(s)) end
function util.CRC(s) return tostring(H.crc(s)) end
function util.SHA256(s) return H.sha256(s) end
function util.MD5(s) return H.md5(s) end
function util.Compress() return nil end
function util.TraceLine(t) return { Hit = false, HitWorld = false, HitPos = t.endpos or Vector(0, 0, 0), Entity = NULL, Fraction = 1, HitNormal = Vector(0, 0, 1), StartPos = t.start } end
util.TraceHull, util.TraceEntity, util.QuickTrace = util.TraceLine, util.TraceLine, function(a, b) return util.TraceLine({ start = a, endpos = a + b }) end
function util.PointContents() return 0 end
function util.IsInWorld() return true end
function util.GetModelInfo() return nil end
function util.KeyValuesToTable() return {} end
function util.TableToKeyValues() return "" end
function util.GetPixelVisibleHandle() return {} end
function util.PixelVisible() return 1 end
function util.ScreenShake() end
function util.Effect() end
function util.Decal() end
function util.SpriteTrail() end
function util.BlastDamage() end
function util.SharedRandom(_, a, b) return (a + b) / 2 end
function util.DateStamp() return "2026-12-02" end
function util.GetUserGroups() return {} end
function util.RelativePathToFull(p) return p end
function util.IsSkyboxVisibleFromPoint() return true end
function util.StringToType(s, t) if t == "number" or t == "int" or t == "float" then return tonumber(s) end if t == "bool" then return tobool(s) end return s end
function util.TypeToString(v) return tostring(v) end
function util.GetSunInfo() return nil end
function util.AimVector() return Vector(1, 0, 0) end
function util.IntersectRayWithOBB() return nil end
function util.IntersectRayWithPlane() return nil end
function util.FullPathToRelative_Menu(p) return p end
file = file or {}
setmetatable(file, { __index = function() return function() end end })
function file.Exists(p, where) return H.file_exists(p, where or "GAME") end
function file.Read(p, where) return H.file_read(p, where or "DATA") end
function file.Find(p, where) return H.file_find(p, where or "GAME") end
function file.IsDir() return false end
function file.Size() return 0 end
function file.Time() return 0 end
function file.Write() end
function file.Append() end
function file.CreateDir() end
function file.Delete() end
function file.Open() return nil end
team = team or {}
setmetatable(team, { __index = function() return function() end end })
function team.GetColor() return Color(100, 150, 245) end
function team.GetName() return "Citizen" end
function team.GetAllTeams() return {} end
function team.NumPlayers() return 0 end
function team.GetPlayers() return {} end
function team.Valid() return true end
