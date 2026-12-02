--[[
    The C++ side of Garry's Mod's client, in Lua, to run GMod's own Lua (includes, Derma, the default
    skin) and AIS's client Lua offline (tools/gui_render, dev tool). Everything Lua in GMod is GMod's
    real file; this file stands in for what the engine provides: the core Panel (layout, docking,
    painting order, a Label's text), surface/render/cam drawing (handed to HOST, the Python painter),
    Vector/Angle/VMatrix, entities and their bones (from the model files), include/require, timers,
    convars and the libraries the GUI doesn't need (no-ops).

    HOST (Python, render_gui.py): resolve(name, dir), source(path), rect, outlined, textured, text,
    textsize, font, clip, bones, draw_model, begin3d, end3d, material_size, log.
--]]
unpack = unpack or table.unpack
CLIENT, SERVER, MENU_DLL = true, false, false
GAMEMODE_NAME = "darkrp"
VERSION, VERSIONSTR, BRANCH = 241029, "2024.10.29", "x86-64"
local H = HOST

-- ---------------------------------------------------------------- clock, screen, messages
local clock = 100
function CurTime() return clock end
function RealTime() return clock end
function SysTime() return clock end
function UnPredictedCurTime() return clock end
function FrameTime() return 1 / 60 end
function RealFrameTime() return 1 / 60 end
function FrameNumber() return math.floor(clock * 60) end
function ENGINE_ADVANCE(dt) clock = clock + dt end
SCREEN_W, SCREEN_H = 1920, 1080
function ScrW() return SCREEN_W end
function ScrH() return SCREEN_H end
function Msg(...) H.log(table.concat({ ... })) end
function MsgN(...) H.log(table.concat({ ... })) end
function MsgC(...)
    local t = {}
    for _, v in ipairs({ ... }) do if type(v) ~= "table" then t[#t + 1] = tostring(v) end end
    H.log(table.concat(t))
end
local rawprint = print
function print(...)
    local t = {}
    for i = 1, select("#", ...) do t[#t + 1] = tostring((select(i, ...))) end
    H.log(table.concat(t, "\t"))
end
ENGINE_ERRORS = {}
function ErrorNoHalt(...) local t = { ... } for k = 1, select("#", ...) do t[k] = tostring(t[k]) end local m = table.concat(t) ENGINE_ERRORS[#ENGINE_ERRORS + 1] = m H.log("[error] " .. m) end
ErrorNoHaltWithStack = ErrorNoHalt
function Error(...) error(table.concat({ ... }), 2) end

-- ---------------------------------------------------------------- types
-- (GMod's type() names the engine's objects: "Vector", "VMatrix", "Panel", "Entity"...; C_type is Lua's.
-- GMod's util.lua builds isvector, ismatrix, ispanel... on it. Colors and other Lua tables stay "table".)
C_type = type
local rawtype = type
function type(v)
    local t = rawtype(v)
    if t == "table" then
        local m = getmetatable(v)
        if m and rawget(m, "__engine") then return rawget(m, "MetaName") or "table" end
    end
    return t
end
function isstring(x) return type(x) == "string" end
function isnumber(x) return type(x) == "number" end
function istable(x) return C_type(x) == "table" end
function isfunction(x) return type(x) == "function" end
function isbool(x) return type(x) == "boolean" end
local metas = {}
function FindMetaTable(name) return metas[name] end
function RegisterMetaTable(name, t) metas[name] = t return t end
local function newmeta(name, parent)
    local m = metas[name] or {}
    m.MetaName = name
    m.__engine = true
    m.__index = m
    if parent then setmetatable(m, { __index = metas[parent] }) end
    metas[name] = m
    return m
end
local function kind(x)
    local m = C_type(x) == "table" and getmetatable(x)
    return m and m.MetaName
end
function isvector(x) return kind(x) == "Vector" end
function isangle(x) return kind(x) == "Angle" end
function ismatrix(x) return kind(x) == "VMatrix" end
function ispanel(x) return C_type(x) == "table" and x.__panel == true end
function isentity(x) local k = kind(x) return k == "Entity" or k == "Player" or k == "Weapon" or k == "NPC" end
IsEntity = isentity
TYPE_NIL, TYPE_BOOL, TYPE_NUMBER, TYPE_STRING, TYPE_TABLE, TYPE_ENTITY, TYPE_VECTOR, TYPE_ANGLE = 0, 1, 3, 4, 5, 9, 10, 11
TYPE_FUNCTION, TYPE_PANEL, TYPE_MATRIX, TYPE_COLOR = 6, 22, 29, 255
function TypeID(x)
    if x == nil then return TYPE_NIL end
    local t = type(x)
    if t == "boolean" then return TYPE_BOOL elseif t == "number" then return TYPE_NUMBER
    elseif t == "string" then return TYPE_STRING elseif t == "function" then return TYPE_FUNCTION end
    if isvector(x) then return TYPE_VECTOR elseif isangle(x) then return TYPE_ANGLE elseif ismatrix(x) then return TYPE_MATRIX
    elseif ispanel(x) then return TYPE_PANEL elseif isentity(x) then return TYPE_ENTITY end
    return TYPE_TABLE
end
function IsValid(x)
    if not x then return false end
    if C_type(x) ~= "table" then return false end
    local f = x.IsValid
    if type(f) == "function" then return f(x) and true or false end
    return false
end

-- ---------------------------------------------------------------- libraries the GUI doesn't need
local function noop() end
local function stublib(name)
    local t = _G[name] or {}
    setmetatable(t, { __index = function(_, k) return noop end })
    _G[name] = t
    return t
end
for _, n in ipairs({ "engine", "game", "system", "gui", "input", "sound", "physenv", "steamworks", "achievements",
    "chat", "jit_util", "debugoverlay", "language", "sql", "net", "umsg", "resource", "construct", "presets",
    "spawnmenu_stub", "permissions", "menu", "frame_blend", "matproxy_stub", "ai", "navmesh", "gmod", "killicon",
    "effects_stub", "halo_stub", "list_stub", "video", "serverlist", "iris", "mesh", "motionsensor", "controlpanel_stub" }) do
    stublib(n)
end
function language.GetPhrase(s) return (s:gsub("^#", "")) end
function sql.Query() return nil end
function sql.TableExists() return false end
function sql.SQLStr(s) return "'" .. tostring(s) .. "'" end
function system.IsWindows() return true end
function system.IsLinux() return false end
function system.IsOSX() return false end
function system.HasFocus() return true end
function system.GetCountry() return "FR" end
function game.SinglePlayer() return true end
function game.GetMap() return "gm_construct" end
function game.IsDedicated() return false end
function game.MaxPlayers() return 2 end
function game.GetWorld() return NULL end
function game.AddParticles() end
function game.AddDecal() end
function engine.ActiveGamemode() return GAMEMODE_NAME end
function engine.GetGames() return {} end
function engine.GetAddons() return {} end
function engine.IsPlayingDemo() return false end
function gui.IsGameUIVisible() return false end
function gui.MousePos() return 0, 0 end
function gui.MouseX() return 0 end
function gui.MouseY() return 0 end
function input.IsKeyDown() return false end
function input.IsMouseDown() return false end
function input.IsShiftDown() return false end
function input.IsControlDown() return false end
function input.GetKeyName(k) return "KEY" .. tostring(k) end
function input.LookupBinding() return nil end
function input.GetCursorPos() return -100, -100 end
local netReceivers = {}
function net.Receive(name, f) netReceivers[name] = f end
function net.Start() end
function net.SendToServer() end
NET_RECEIVERS = netReceivers
function util_stub() end

-- ---------------------------------------------------------------- convars
local cvars_ = {}
local CV = newmeta("ConVar")
function CV:GetInt() return math.floor(tonumber(self.v) or 0) end
function CV:GetFloat() return tonumber(self.v) or 0 end
function CV:GetBool() return (tonumber(self.v) or 0) ~= 0 end
function CV:GetString() return tostring(self.v) end
function CV:GetDefault() return self.d end
function CV:GetName() return self.n end
function CV:SetInt(v) self.v = v end
function CV:SetFloat(v) self.v = v end
function CV:SetBool(v) self.v = v and 1 or 0 end
function CV:SetString(v) self.v = v end
function CV:GetHelpText() return "" end
function CV:GetMin() return nil end
function CV:GetMax() return nil end
function CV:IsFlagSet() return false end
CONVAR_VALUES = {}
local function mkcv(name, def)
    local c = cvars_[name]
    if not c then
        local v = CONVAR_VALUES[name]
        if v == nil then v = def end
        c = setmetatable({ n = name, d = tostring(def or ""), v = v == nil and "" or v }, CV)
        cvars_[name] = c
    end
    return c
end
function CreateConVar(name, def) return mkcv(name, def) end
function CreateClientConVar(name, def) return mkcv(name, def) end
-- (GMod's util.lua replaces GetConVar by a cache around GetConVar_Internal: the engine's own lookup)
local function engineConVar(name) return cvars_[name] or (CONVAR_VALUES[name] ~= nil and mkcv(name, CONVAR_VALUES[name])) or nil end
GetConVar, GetConVar_Internal = engineConVar, engineConVar
function GetConVarNumber(name) local c = GetConVar(name) return c and c:GetFloat() or 0 end
function GetConVarString(name) local c = GetConVar(name) return c and c:GetString() or "" end
function ConVarExists(name) return cvars_[name] ~= nil end
function RunConsoleCommand(name, v) if cvars_[name] then cvars_[name].v = v end end
function AddConsoleCommand() end
for _, n in ipairs({ "FCVAR_ARCHIVE", "FCVAR_REPLICATED", "FCVAR_NOTIFY", "FCVAR_USERINFO", "FCVAR_PROTECTED",
    "FCVAR_CHEAT", "FCVAR_SERVER_CAN_EXECUTE", "FCVAR_CLIENTCMD_CAN_EXECUTE", "FCVAR_LUA_CLIENT", "FCVAR_LUA_SERVER",
    "FCVAR_GAMEDLL", "FCVAR_CLIENTDLL", "FCVAR_PRINTABLEONLY", "FCVAR_UNLOGGED", "FCVAR_NEVER_AS_STRING",
    "FCVAR_SPONLY", "FCVAR_DONTRECORD", "FCVAR_NOT_CONNECTED", "FCVAR_ARCHIVE_XBOX", "FCVAR_DEMO", "FCVAR_UNREGISTERED",
    "FCVAR_NONE", "FCVAR_HIDDEN" }) do _G[n] = 0 end

-- ---------------------------------------------------------------- include / require
local dirstack = {}
local function run(path, chunkname)
    local src = H.source(path)
    if not src then error("no source: " .. tostring(path)) end
    local f, err = loadstring(src, "@" .. (chunkname or path))
    if not f then error(err) end
    local dir = path:match("^(.*)[/\\]") or ""
    dirstack[#dirstack + 1] = dir
    local ok, r = xpcall(f, debug.traceback)
    dirstack[#dirstack] = nil
    if not ok then
        ENGINE_ERRORS[#ENGINE_ERRORS + 1] = tostring(r)
        H.log("[error] " .. tostring(r))
        return nil
    end
    return r
end
ENGINE_RUN = run
function include(name)
    local path = H.resolve(name, dirstack[#dirstack] or "")
    if not path then
        local m = "include: not found " .. tostring(name)
        ENGINE_ERRORS[#ENGINE_ERRORS + 1] = m
        H.log("[error] " .. m)
        return
    end
    return run(path)
end
function AddCSLuaFile() end
local required = {}
function require(name)
    if required[name] ~= nil then return end
    local path = H.resolve("includes/modules/" .. name .. ".lua", "")
    required[name] = true
    if path then run(path) else H.log("require: no module " .. name) end
end
function CompileString(src, name)
    local f, err = loadstring(src, name)
    return f or err
end
function RunString(src, name) local f = loadstring(src, name) if f then f() end end

-- ---------------------------------------------------------------- Vector / Angle / VMatrix
local VEC = newmeta("Vector")
local function vec(x, y, z) return setmetatable({ x = x or 0, y = y or 0, z = z or 0 }, VEC) end
function Vector(x, y, z)
    if C_type(x) == "table" then return vec(x.x, x.y, x.z) end
    if type(x) == "string" then local a, b, c = x:match("(%S+)%s+(%S+)%s+(%S+)") return vec(tonumber(a), tonumber(b), tonumber(c)) end
    return vec(x, y, z)
end
VEC.__index = function(t, k)
    if k == 1 then return rawget(t, "x") elseif k == 2 then return rawget(t, "y") elseif k == 3 then return rawget(t, "z") end
    return VEC[k]
end
VEC.__add = function(a, b) return vec(a.x + b.x, a.y + b.y, a.z + b.z) end
VEC.__sub = function(a, b) return vec(a.x - b.x, a.y - b.y, a.z - b.z) end
VEC.__unm = function(a) return vec(-a.x, -a.y, -a.z) end
VEC.__mul = function(a, b)
    if type(a) == "number" then return vec(b.x * a, b.y * a, b.z * a) end
    if type(b) == "number" then return vec(a.x * b, a.y * b, a.z * b) end
    return vec(a.x * b.x, a.y * b.y, a.z * b.z)
end
VEC.__div = function(a, b)
    if type(b) == "number" then return vec(a.x / b, a.y / b, a.z / b) end
    return vec(a.x / b.x, a.y / b.y, a.z / b.z)
end
VEC.__eq = function(a, b) return a.x == b.x and a.y == b.y and a.z == b.z end
VEC.__tostring = function(a) return string.format("%f %f %f", a.x, a.y, a.z) end
function VEC:Length() return math.sqrt(self.x ^ 2 + self.y ^ 2 + self.z ^ 2) end
function VEC:LengthSqr() return self.x ^ 2 + self.y ^ 2 + self.z ^ 2 end
function VEC:Length2D() return math.sqrt(self.x ^ 2 + self.y ^ 2) end
function VEC:Length2DSqr() return self.x ^ 2 + self.y ^ 2 end
function VEC:Distance(o) return (self - o):Length() end
function VEC:DistToSqr(o) return (self - o):LengthSqr() end
function VEC:GetNormalized() local l = self:Length() if l == 0 then return vec(0, 0, 0) end return self / l end
VEC.GetNormal = VEC.GetNormalized
function VEC:Normalize() local l = self:Length() if l > 0 then self.x, self.y, self.z = self.x / l, self.y / l, self.z / l end end
function VEC:Dot(o) return self.x * o.x + self.y * o.y + self.z * o.z end
VEC.DotProduct = VEC.Dot
function VEC:Cross(o) return vec(self.y * o.z - self.z * o.y, self.z * o.x - self.x * o.z, self.x * o.y - self.y * o.x) end
function VEC:Set(o) self.x, self.y, self.z = o.x, o.y, o.z end
function VEC:SetUnpacked(x, y, z) self.x, self.y, self.z = x, y, z end
function VEC:Unpack() return self.x, self.y, self.z end
function VEC:Add(o) self.x, self.y, self.z = self.x + o.x, self.y + o.y, self.z + o.z return self end
function VEC:Sub(o) self.x, self.y, self.z = self.x - o.x, self.y - o.y, self.z - o.z return self end
function VEC:Mul(s) if type(s) == "number" then self.x, self.y, self.z = self.x * s, self.y * s, self.z * s else self.x, self.y, self.z = self.x * s.x, self.y * s.y, self.z * s.z end return self end
function VEC:Div(s) self.x, self.y, self.z = self.x / s, self.y / s, self.z / s return self end
function VEC:Zero() self.x, self.y, self.z = 0, 0, 0 end
function VEC:IsZero() return self.x == 0 and self.y == 0 and self.z == 0 end
function VEC:IsEqualTol(o, t) return math.abs(self.x - o.x) <= t and math.abs(self.y - o.y) <= t and math.abs(self.z - o.z) <= t end
function VEC:Angle()
    local yaw, pitch
    if self.y == 0 and self.x == 0 then
        yaw = 0
        pitch = self.z > 0 and 270 or 90
    else
        yaw = math.deg(math.atan2(self.y, self.x))
        if yaw < 0 then yaw = yaw + 360 end
        pitch = math.deg(math.atan2(-self.z, math.sqrt(self.x ^ 2 + self.y ^ 2)))
        if pitch < 0 then pitch = pitch + 360 end
    end
    return Angle(pitch, yaw, 0)
end
VEC.AngleEx = VEC.Angle
function VEC:ToTable() return { self.x, self.y, self.z } end
function VEC:WithinAABox(a, b)
    return self.x >= math.min(a.x, b.x) and self.x <= math.max(a.x, b.x) and self.y >= math.min(a.y, b.y)
        and self.y <= math.max(a.y, b.y) and self.z >= math.min(a.z, b.z) and self.z <= math.max(a.z, b.z)
end
function VEC:Rotate(a) local m = Matrix() m:Rotate(a) local r = m * self self.x, self.y, self.z = r.x, r.y, r.z end
vector_origin, vector_up = Vector(0, 0, 0), Vector(0, 0, 1)

local ANG = newmeta("Angle")
local function ang(p, y, r) return setmetatable({ p = p or 0, y = y or 0, r = r or 0 }, ANG) end
function Angle(p, y, r)
    if C_type(p) == "table" then return ang(p.p, p.y, p.r) end
    if type(p) == "string" then local a, b, c = p:match("(%S+)%s+(%S+)%s+(%S+)") return ang(tonumber(a), tonumber(b), tonumber(c)) end
    return ang(p, y, r)
end
ANG.__index = function(t, k)
    if k == "pitch" or k == 1 or k == "x" then return rawget(t, "p") elseif k == "yaw" or k == 2 then return rawget(t, "y")
    elseif k == "roll" or k == 3 or k == "z" then return rawget(t, "r") end
    return ANG[k]
end
ANG.__newindex = function(t, k, v)
    if k == "pitch" or k == 1 or k == "x" then rawset(t, "p", v) elseif k == "yaw" or k == 2 then rawset(t, "y", v)
    elseif k == "roll" or k == 3 or k == "z" then rawset(t, "r", v) else rawset(t, k, v) end
end
ANG.__add = function(a, b) return ang(a.p + b.p, a.y + b.y, a.r + b.r) end
ANG.__sub = function(a, b) return ang(a.p - b.p, a.y - b.y, a.r - b.r) end
ANG.__unm = function(a) return ang(-a.p, -a.y, -a.r) end
ANG.__mul = function(a, b) if type(a) == "number" then a, b = b, a end return ang(a.p * b, a.y * b, a.r * b) end
ANG.__eq = function(a, b) return a.p == b.p and a.y == b.y and a.r == b.r end
ANG.__tostring = function(a) return string.format("%f %f %f", a.p, a.y, a.r) end
local function basis(a)
    local sp, cp = math.sin(math.rad(a.p)), math.cos(math.rad(a.p))
    local sy, cy = math.sin(math.rad(a.y)), math.cos(math.rad(a.y))
    local sr, cr = math.sin(math.rad(a.r)), math.cos(math.rad(a.r))
    local f = vec(cp * cy, cp * sy, -sp)
    local r = vec(-1 * sr * sp * cy + -1 * cr * -sy, -1 * sr * sp * sy + -1 * cr * cy, -1 * sr * cp)
    local u = vec(cr * sp * cy + -sr * -sy, cr * sp * sy + -sr * cy, cr * cp)
    return f, r, u
end
function ANG:Forward() local f = basis(self) return f end
function ANG:Right() local _, r = basis(self) return r end
function ANG:Up() local _, _, u = basis(self) return u end
function ANG:Set(o) self.p, self.y, self.r = o.p, o.y, o.r end
function ANG:SetUnpacked(p, y, r) self.p, self.y, self.r = p, y, r end
function ANG:Unpack() return self.p, self.y, self.r end
function ANG:Zero() self.p, self.y, self.r = 0, 0, 0 end
function ANG:IsZero() return self.p == 0 and self.y == 0 and self.r == 0 end
function ANG:Normalize() self.p, self.y, self.r = math.NormalizeAngle(self.p), math.NormalizeAngle(self.y), math.NormalizeAngle(self.r) end
function ANG:RotateAroundAxis(axis, deg)
    local m = Matrix()
    m:Rotate(self)
    local r = Matrix()
    r:SetAngles(Angle(0, 0, 0))
    -- (rotation about an arbitrary axis: Rodrigues)
    local a = axis:GetNormalized()
    local c, s = math.cos(math.rad(deg)), math.sin(math.rad(deg))
    local t = 1 - c
    local R = {
        { t * a.x * a.x + c, t * a.x * a.y - s * a.z, t * a.x * a.z + s * a.y },
        { t * a.x * a.y + s * a.z, t * a.y * a.y + c, t * a.y * a.z - s * a.x },
        { t * a.x * a.z - s * a.y, t * a.y * a.z + s * a.x, t * a.z * a.z + c },
    }
    local out = Matrix()
    for i = 1, 3 do
        for j = 1, 3 do
            local v = 0
            for k = 1, 3 do v = v + R[i][k] * m.m[k][j] end
            out.m[i][j] = v
        end
    end
    local na = out:GetAngles()
    self.p, self.y, self.r = na.p, na.y, na.r
end
function ANG:ToTable() return { self.p, self.y, self.r } end
angle_zero = Angle(0, 0, 0)

local MAT = newmeta("VMatrix")
local function newm()
    return setmetatable({ m = { { 1, 0, 0, 0 }, { 0, 1, 0, 0 }, { 0, 0, 1, 0 }, { 0, 0, 0, 1 } } }, MAT)
end
function Matrix(t)
    local o = newm()
    if C_type(t) == "table" and getmetatable(t) ~= FindMetaTable("VMatrix") then
        for i = 1, 4 do for j = 1, 4 do o.m[i][j] = (t[i] and t[i][j]) or o.m[i][j] end end
    elseif C_type(t) == "table" then
        for i = 1, 4 do for j = 1, 4 do o.m[i][j] = t.m[i][j] end end
    end
    return o
end
local function mmul(a, b)
    local o = newm()
    for i = 1, 4 do
        for j = 1, 4 do
            local v = 0
            for k = 1, 4 do v = v + a.m[i][k] * b.m[k][j] end
            o.m[i][j] = v
        end
    end
    return o
end
MAT.__mul = function(a, b)
    if isvector(b) then
        local m = a.m
        return vec(m[1][1] * b.x + m[1][2] * b.y + m[1][3] * b.z + m[1][4],
            m[2][1] * b.x + m[2][2] * b.y + m[2][3] * b.z + m[2][4],
            m[3][1] * b.x + m[3][2] * b.y + m[3][3] * b.z + m[3][4])
    end
    return mmul(a, b)
end
function MAT:Set(o) for i = 1, 4 do for j = 1, 4 do self.m[i][j] = o.m[i][j] end end end
function MAT:SetUnpacked(...) local v = { ... } for i = 1, 4 do for j = 1, 4 do self.m[i][j] = v[(i - 1) * 4 + j] end end end
function MAT:Unpack() local t = {} for i = 1, 4 do for j = 1, 4 do t[#t + 1] = self.m[i][j] end end return unpack(t) end
function MAT:ToTable() local t = {} for i = 1, 4 do t[i] = { unpack(self.m[i]) } end return t end
function MAT:GetField(r, c) return self.m[r][c] end
function MAT:SetField(r, c, v) self.m[r][c] = v end
function MAT:GetTranslation() return vec(self.m[1][4], self.m[2][4], self.m[3][4]) end
function MAT:SetTranslation(v) self.m[1][4], self.m[2][4], self.m[3][4] = v.x, v.y, v.z end
function MAT:GetForward() return vec(self.m[1][1], self.m[2][1], self.m[3][1]) end
function MAT:GetRight() return vec(-self.m[1][2], -self.m[2][2], -self.m[3][2]) end
function MAT:GetUp() return vec(self.m[1][3], self.m[2][3], self.m[3][3]) end
function MAT:SetForward(v) self.m[1][1], self.m[2][1], self.m[3][1] = v.x, v.y, v.z end
function MAT:SetRight(v) self.m[1][2], self.m[2][2], self.m[3][2] = -v.x, -v.y, -v.z end
function MAT:SetUp(v) self.m[1][3], self.m[2][3], self.m[3][3] = v.x, v.y, v.z end
function MAT:GetScale()
    local function len(c) return math.sqrt(self.m[1][c] ^ 2 + self.m[2][c] ^ 2 + self.m[3][c] ^ 2) end
    return vec(len(1), len(2), len(3))
end
function MAT:SetAngles(a)
    local f, r, u = basis(a)
    local s = self:GetScale()
    self.m[1][1], self.m[2][1], self.m[3][1] = f.x, f.y, f.z
    self.m[1][2], self.m[2][2], self.m[3][2] = -r.x, -r.y, -r.z
    self.m[1][3], self.m[2][3], self.m[3][3] = u.x, u.y, u.z
end
function MAT:GetAngles()
    local m = self.m
    local fx, fy, fz = m[1][1], m[2][1], m[3][1]
    local lx, ly, lz = m[1][2], m[2][2], m[3][2]
    local uz = m[3][3]
    local xy = math.sqrt(fx * fx + fy * fy)
    local p, y, r
    if xy > 0.001 then
        y = math.deg(math.atan2(fy, fx))
        p = math.deg(math.atan2(-fz, xy))
        r = math.deg(math.atan2(lz, uz))
    else
        y = math.deg(math.atan2(-lx, ly))
        p = math.deg(math.atan2(-fz, xy))
        r = 0
    end
    return Angle(p, y, r)
end
function MAT:Translate(v) local t = newm() t.m[1][4], t.m[2][4], t.m[3][4] = v.x, v.y, v.z self:Set(mmul(self, t)) end
function MAT:Scale(v) local t = newm() t.m[1][1], t.m[2][2], t.m[3][3] = v.x, v.y, v.z self:Set(mmul(self, t)) end
function MAT:Rotate(a) local t = newm() t:SetAngles(a) self:Set(mmul(self, t)) end
function MAT:SetScale(v) local t = newm() t.m[1][1], t.m[2][2], t.m[3][3] = v.x, v.y, v.z local r = newm() r:SetAngles(self:GetAngles()) local o = mmul(r, t) o:SetTranslation(self:GetTranslation()) self:Set(o) end
function MAT:Identity() self:Set(newm()) end
function MAT:IsIdentity() for i = 1, 4 do for j = 1, 4 do if self.m[i][j] ~= (i == j and 1 or 0) then return false end end end return true end
function MAT:GetInverse()
    -- (general 4x4 inverse, Gauss-Jordan)
    local a, inv = {}, {}
    for i = 1, 4 do a[i] = { unpack(self.m[i]) } inv[i] = { 0, 0, 0, 0 } inv[i][i] = 1 end
    for c = 1, 4 do
        local p = c
        for r = c + 1, 4 do if math.abs(a[r][c]) > math.abs(a[p][c]) then p = r end end
        if math.abs(a[p][c]) < 1e-12 then return nil end
        a[c], a[p] = a[p], a[c]
        inv[c], inv[p] = inv[p], inv[c]
        local d = a[c][c]
        for j = 1, 4 do a[c][j] = a[c][j] / d inv[c][j] = inv[c][j] / d end
        for r = 1, 4 do
            if r ~= c then
                local f = a[r][c]
                for j = 1, 4 do a[r][j] = a[r][j] - f * a[c][j] inv[r][j] = inv[r][j] - f * inv[c][j] end
            end
        end
    end
    local o = newm()
    o.m = inv
    return o
end
MAT.GetInverseTR = MAT.GetInverse
function MAT:Invert() local i = self:GetInverse() if i then self:Set(i) return true end return false end
MAT.InvertTR = MAT.Invert

function LocalToWorld(lpos, lang, opos, oang)
    local m = Matrix() m:SetTranslation(opos) m:Rotate(oang)
    local l = Matrix() l:SetTranslation(lpos) l:Rotate(lang)
    local r = m * l
    return r:GetTranslation(), r:GetAngles()
end
function WorldToLocal(wpos, wang, opos, oang)
    local m = Matrix() m:SetTranslation(opos) m:Rotate(oang)
    local w = Matrix() w:SetTranslation(wpos) w:Rotate(wang)
    local r = m:GetInverse() * w
    return r:GetTranslation(), r:GetAngles()
end

-- ---------------------------------------------------------------- timers
timer = {}
local timers, simple = {}, {}
function timer.Simple(d, f) simple[#simple + 1] = { t = clock + (d or 0), f = f } end
function timer.Create(name, d, reps, f) timers[name] = { d = d, reps = reps, f = f, t = clock + d, n = 0 } end
function timer.Remove(name) timers[name] = nil end
function timer.Exists(name) return timers[name] ~= nil end
function timer.Adjust(name, d, reps, f) local t = timers[name] if t then t.d = d or t.d t.reps = reps or t.reps t.f = f or t.f end end
function timer.Start() end
function timer.Stop() end
function timer.Pause() end
function timer.UnPause() end
function timer.Toggle() end
function timer.TimeLeft() return 0 end
function timer.RepsLeft() return 0 end
function ENGINE_TIMERS()
    local due = {}
    for i = #simple, 1, -1 do if simple[i].t <= clock then due[#due + 1] = simple[i].f table.remove(simple, i) end end
    for i = #due, 1, -1 do local ok, e = xpcall(due[i], debug.traceback) if not ok then ErrorNoHalt(e) end end
    for name, t in pairs(timers) do
        if t.t <= clock then
            t.n = t.n + 1
            t.t = clock + t.d
            local ok, e = xpcall(t.f, debug.traceback)
            if not ok then ErrorNoHalt(e) end
            if t.reps and t.reps > 0 and t.n >= t.reps then timers[name] = nil end
        end
    end
end

-- ---------------------------------------------------------------- misc engine globals
function Material(path, params)
    local w, h, ok = H.material_size(path)
    local m = { path = path, w = w or 1, h = h or 1, ok = ok }
    function m:GetTexture() local s = self return { Width = function() return s.w end, Height = function() return s.h end, GetName = function() return s.path end } end
    function m:IsError() return not self.ok end
    function m:GetName() return self.path end
    function m:Width() return self.w end
    function m:Height() return self.h end
    function m:GetInt() return 0 end
    function m:GetFloat() return 0 end
    function m:GetString() return "" end
    function m:GetVector() return Vector(1, 1, 1) end
    function m:SetInt() end
    function m:SetFloat() end
    function m:SetVector() end
    function m:SetTexture() end
    function m:SetUndefined() end
    function m:Recompute() end
    function m:GetShader() return "UnlitGeneric" end
    -- (a texel: the default skin takes its colours from its own texture)
    function m:GetColor(x, y) local r, g, b, a = H.texel(self.path, x, y) return Color(r, g, b, a) end
    function m:GetKeyValues() return {} end
    return m
end
function CreateMaterial(name, shader, params) return Material(name) end
function GetRenderTarget(name) return { GetName = function() return name end, Width = function() return 1 end, Height = function() return 1 end } end
GetRenderTargetEx = GetRenderTarget
function DisableClipping(b) return false end
function Sound(s) return s end
function SoundDuration() return 0 end
function Localize(s, d) return d or s end
function PrecacheParticleSystem() end
function ParticleEffect() end
function DynamicLight() return {} end
function EyePos() return Vector(0, 0, 64) end
function EyeAngles() return Angle(0, 0, 0) end
function EyeVector() return Vector(1, 0, 0) end
function GetViewEntity() return LocalPlayer() end
function VGUIFrameTime() return clock end
function VGUIRect() end
function IsInGame() return true end
function IsFirstTimePredicted() return true end
function SetClipboardText() end
function SuppressHostEvents() end
function ProtectedCall(f, ...) return pcall(f, ...) end
function CompileFile(p) local path = H.resolve(p, "") return path and loadstring(H.source(path), p) end
function HTTP() end
function OnModelLoaded() end
function GetHostName() return "offline" end
function IsMounted() return true end
function GetGlobalBool() return false end
function GetGlobalInt() return 0 end
function GetGlobalFloat() return 0 end
function GetGlobalString() return "" end
function GetGlobalEntity() return NULL end
function SetGlobalBool() end
function SetGlobalInt() end
function GetGlobal2Bool() return false end
function GetGlobal2Int() return 0 end
function LerpVector(t, a, b) return a + (b - a) * t end
function LerpAngle(t, a, b) return a + (b - a) * t end
function AccessorFunc(tab, varname, name, iForce)
    tab["Get" .. name] = function(self) return self[varname] end
    tab["Set" .. name] = function(self, v)
        if iForce == 1 then v = tostring(v) elseif iForce == 2 then v = tonumber(v) elseif iForce == 3 then v = tobool(v) end
        self[varname] = v
    end
end
JS_Language = function() end
function LoadPresets() return {} end
function SavePresets() end
SENSORBONE = setmetatable({}, { __index = function() return 0 end })

-- ---------------------------------------------------------------- engine-side keys and enums (values from GMod)
DOCK_NONE, FILL, LEFT, RIGHT, TOP, BOTTOM, NODOCK = 0, 1, 2, 3, 4, 5, 0
TEXT_ALIGN_LEFT, TEXT_ALIGN_CENTER, TEXT_ALIGN_RIGHT, TEXT_ALIGN_TOP, TEXT_ALIGN_BOTTOM = 0, 1, 2, 3, 4
MOUSE_LEFT, MOUSE_RIGHT, MOUSE_MIDDLE, MOUSE_4, MOUSE_5, MOUSE_WHEEL_UP, MOUSE_WHEEL_DOWN = 107, 108, 109, 110, 111, 112, 113
EF_BONEMERGE, EF_BONEMERGE_FASTCULL, EF_NODRAW, EF_NOSHADOW, EF_PARENT_ANIMATES = 1, 128, 32, 16, 512
STUDIO_RENDER, STUDIO_SKIP_DECALS, STUDIO_TWOPASS, STUDIO_SHADOWDEPTHTEXTURE = 1, 0x100000, 0x8, 0x40000000
RENDERGROUP_OPAQUE, RENDERGROUP_TRANSLUCENT, RENDERGROUP_BOTH = 7, 8, 9
RENDERMODE_NORMAL, RENDERMODE_TRANSCOLOR, RENDERMODE_TRANSALPHA = 0, 1, 4
BOX_FRONT, BOX_BACK, BOX_RIGHT, BOX_LEFT, BOX_TOP, BOX_BOTTOM = 0, 1, 2, 3, 4, 5
STENCIL_ALWAYS, STENCIL_KEEP, STENCIL_REPLACE, STENCIL_EQUAL, STENCIL_NEVER, STENCIL_ZERO = 8, 1, 3, 3, 1, 2
MATERIAL_FOG_NONE, MATERIAL_CULLMODE_CCW, MATERIAL_CULLMODE_CW = 0, 0, 1
BLEND_ONE, BLEND_ZERO, BLEND_SRC_ALPHA, BLEND_ONE_MINUS_SRC_ALPHA, BLENDFUNC_ADD = 1, 0, 4, 5, 0
TEXFILTER = { NONE = 0, POINT = 1, LINEAR = 2, ANISOTROPIC = 3 }
for i = 0, 160 do _G["KEY_" .. i] = i end
KEY_NONE, KEY_ESCAPE, KEY_ENTER, KEY_TAB, KEY_SPACE, KEY_LSHIFT, KEY_RSHIFT, KEY_LCONTROL, KEY_BACKSPACE, KEY_DELETE = 0, 70, 64, 67, 65, 79, 80, 83, 66, 73
KEY_I, KEY_E, KEY_Q, KEY_C, KEY_F, KEY_G, KEY_R, KEY_T, KEY_B = 19, 15, 27, 13, 16, 17, 28, 30, 12
for i = 0, 9 do _G["KEY_" .. i] = i + 1 end
for i, c in ipairs({ "A", "B", "C", "D", "E", "F", "G", "H", "I", "J", "K", "L", "M", "N", "O", "P", "Q", "R", "S", "T", "U", "V", "W", "X", "Y", "Z" }) do _G["KEY_" .. c] = 10 + i end
for i = 1, 12 do _G["KEY_F" .. i] = 91 + i end
KEY_UP, KEY_DOWN, KEY_LEFT, KEY_RIGHT = 88, 90, 89, 91
IN_ATTACK, IN_JUMP, IN_DUCK, IN_FORWARD, IN_BACK, IN_USE, IN_RELOAD, IN_SPEED, IN_WALK, IN_ATTACK2 = 1, 2, 4, 8, 16, 32, 8192, 131072, 262144, 2048
IN_CANCEL, IN_LEFT, IN_RIGHT, IN_MOVELEFT, IN_MOVERIGHT, IN_RUN, IN_ALT1, IN_ALT2, IN_SCORE, IN_ZOOM = 64, 128, 256, 512, 1024, 4096, 16384, 32768, 65536, 524288
IN_WEAPON1, IN_WEAPON2, IN_BULLRUSH, IN_GRENADE1, IN_GRENADE2 = 1048576, 2097152, 4194304, 8388608, 16777216
gameevent = { Listen = function() end }
HITGROUP_GENERIC, HITGROUP_HEAD, HITGROUP_CHEST, HITGROUP_STOMACH, HITGROUP_LEFTARM, HITGROUP_RIGHTARM, HITGROUP_LEFTLEG, HITGROUP_RIGHTLEG, HITGROUP_GEAR = 0, 1, 2, 3, 4, 5, 6, 7, 10
DMG_GENERIC, DMG_BULLET, DMG_SLASH, DMG_BURN, DMG_BLAST, DMG_CLUB, DMG_FALL, DMG_CRUSH = 0, 2, 4, 8, 64, 128, 32, 1
COLLISION_GROUP_NONE, COLLISION_GROUP_DEBRIS, COLLISION_GROUP_WEAPON, COLLISION_GROUP_WORLD = 0, 1, 11, 20
SOLID_NONE, SOLID_VPHYSICS, SOLID_BBOX, MOVETYPE_NONE, MOVETYPE_VPHYSICS, MOVETYPE_WALK, MOVETYPE_NOCLIP = 0, 6, 2, 0, 6, 2, 8
SIMPLE_USE, CONTINUOUS_USE, USE_TOGGLE = 1, 0, 3
OBS_MODE_NONE, OBS_MODE_IN_EYE, OBS_MODE_CHASE, OBS_MODE_ROAMING = 0, 4, 5, 6
TEAM_UNASSIGNED, TEAM_SPECTATOR, TEAM_CONNECTING = 1001, 1002, 0
SF_PHYSPROP_MOTIONDISABLED, FVPHYSICS_PLAYER_HELD = 8, 4
NOTIFY_GENERIC, NOTIFY_ERROR, NOTIFY_UNDO, NOTIFY_HINT, NOTIFY_CLEANUP = 0, 1, 2, 3, 4
ACT_VM_IDLE, ACT_GMOD_GESTURE_ITEM_DROP = 183, 1983
ACT_NAMES = {}
for i, n in ipairs({ "ACT_HL2MP_IDLE", "ACT_HL2MP_IDLE_AR2", "ACT_HL2MP_IDLE_CAMERA", "ACT_HL2MP_IDLE_CROSSBOW",
    "ACT_HL2MP_IDLE_DUEL", "ACT_HL2MP_IDLE_FIST", "ACT_HL2MP_IDLE_GRENADE", "ACT_HL2MP_IDLE_KNIFE", "ACT_HL2MP_IDLE_MAGIC",
    "ACT_HL2MP_IDLE_MELEE", "ACT_HL2MP_IDLE_MELEE2", "ACT_HL2MP_IDLE_PASSIVE", "ACT_HL2MP_IDLE_PHYSGUN",
    "ACT_HL2MP_IDLE_PISTOL", "ACT_HL2MP_IDLE_REVOLVER", "ACT_HL2MP_IDLE_RPG", "ACT_HL2MP_IDLE_SHOTGUN",
    "ACT_HL2MP_IDLE_SLAM", "ACT_HL2MP_IDLE_SMG1", "ACT_HL2MP_IDLE_CROUCH", "ACT_HL2MP_WALK", "ACT_HL2MP_RUN",
    "ACT_HL2MP_WALK_CROUCH", "ACT_HL2MP_SIT", "ACT_HL2MP_JUMP_SLAM", "ACT_IDLE", "ACT_WALK", "ACT_RUN" }) do
    _G[n] = 1779 + i
    ACT_NAMES[1779 + i] = n
end
ACT_INVALID, ACT_BITS = -1, 0
-- (the engine's other activities: numbered on first use, the same name always the same number)
do
    local nextact = 3000
    setmetatable(_G, { __index = function(t, k)
        if type(k) == "string" and k:sub(1, 4) == "ACT_" then
            nextact = nextact + 1
            rawset(t, k, nextact)
            ACT_NAMES[nextact] = k
            return nextact
        end
    end })
end
SCREENFADE = { IN = 1, OUT = 2 }
CHAN_AUTO, CHAN_WEAPON, CHAN_ITEM, SNDLVL_NORM = 0, 1, 3, 75
PLAYERANIMEVENT_ATTACK_PRIMARY, PLAYERANIMEVENT_RELOAD = 0, 3
GESTURE_SLOT_CUSTOM, GESTURE_SLOT_ATTACK_AND_RELOAD = 6, 0
CONTENTS_SOLID, MASK_SOLID, MASK_SHOT, MASK_PLAYERSOLID, MASK_SOLID_BRUSHONLY, MASK_NPCWORLDSTATIC = 1, 33570827, 1174421507, 33636363, 16395, 131083
