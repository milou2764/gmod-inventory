"""Offline check of the inventory key shared with TacRP's grenade menu (lua/advinv/sh_tacrp.lua, client).

The hook AdvInv_KeyUsedOnHold says whether holding a key does something else with the weapon in hand:
cl_inventory.lua then opens the inventory on a tap only. TacRP's rule, read from its code
(weapons/tacrp_base/cl_radialmenu.lua DrawGrenadeHUD): the menu key is the weapon's GrenadeMenuKey
(IN_GRENADE2, IN_RELOAD for the knives' grenade attachments); with +grenade1/+grenade2 bound to no
key, TacRP reads G/H itself (TacRP.GRENADE1_Backup/GRENADE2_Backup). Workshop Lua is never run.
"""
import sys
from pathlib import Path

import lupa

ROOT = Path(__file__).resolve().parents[2] / "lua" / "advinv"
L = lupa.LuaRuntime(unpack_returned_tuples=True)

L.execute(r"""
SERVER, CLIENT = false, true
IN_RELOAD, IN_GRENADE1, IN_GRENADE2 = 8192, 8388608, 16777216
KEY_G, KEY_H, KEY_I, KEY_R = 17, 18, 19, 28
function istable(x) return type(x) == "table" end
function isstring(x) return type(x) == "string" end
function IsValid(x) return type(x) == "table" and not x.removed end
function string.Trim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
HOOKS = {}
hook = {
    Add = function(name, id, f) HOOKS[name] = HOOKS[name] or {} HOOKS[name][id] = f end,
    Run = function(name, ...)
        for _, f in pairs(HOOKS[name] or {}) do
            local r = f(...)
            if r ~= nil then return r end
        end
    end,
}
weapons = { GetStored = function() return nil end }
game = { GetAmmoID = function() return -1 end }
AdvInv = { WeaponCategory = {}, WeaponBlacklist = {}, Grenades = {}, GrenadeOfAmmo = function() end, Config = {} }

BINDS = {}           -- key -> command
-- (the engine compares binds without case)
function key_of(cmd) for k, c in pairs(BINDS) do if string.lower(c) == string.lower(cmd) then return k end end end
input = {
    LookupBinding = function(cmd) return key_of(cmd) and "x" or nil end,
    LookupKeyBinding = function(key) return BINDS[key] end,
}
MENU = true
TacRP = {
    QuickNades = {}, GRENADE1_Backup = KEY_G, GRENADE2_Backup = KEY_H,
    ConVars = { nademenu = { GetBool = function() return MENU end } },
}
HELD = nil
PLY = { GetActiveWeapon = function() return HELD end }
function LocalPlayer() return PLY end
function tacrp(menuKey, quick)
    return { ArcticTacRP = true, GrenadeMenuKey = menuKey, IsQuickNadeAllowed = function() return quick ~= false end }
end
""")
L.execute((ROOT / "sh_tacrp.lua").read_text(encoding="utf-8"))
G = L.globals()

fails = []


def case(name, key, held, binds=None, menu=True, want=False):
    G.BINDS = L.table_from(binds or {})
    G.MENU = menu
    G.HELD = held
    got = G.hook.Run("AdvInv_KeyUsedOnHold", key) is True
    print(("ok  " if got == want else "FAIL") + f" {name}: {got}")
    if got != want:
        fails.append(name)


K = {n: G[n] for n in ("KEY_G", "KEY_H", "KEY_I", "KEY_R")}
rifle = G.tacrp(G.IN_GRENADE2)
case("H with +grenade2 unbound (TacRP reads H)", K["KEY_H"], rifle, want=True)
case("I, the default inventory key", K["KEY_I"], rifle, want=False)
case("G is the quick throw, not the menu", K["KEY_G"], rifle, want=False)
case("I bound to +grenade2", K["KEY_I"], rifle, {K["KEY_I"]: "+grenade2"}, want=True)
case("H once +grenade2 has its own key (TacRP stops reading H)", K["KEY_H"], rifle, {K["KEY_I"]: "+grenade2"}, want=False)
case("bind written in capitals", K["KEY_I"], rifle, {K["KEY_I"]: "+GRENADE2"}, want=True)
case("grenade menu turned off (tacrp_nademenu 0)", K["KEY_H"], rifle, menu=False, want=False)
case("weapon without quick grenades", K["KEY_H"], G.tacrp(G.IN_GRENADE2, False), want=False)
case("knife with a grenade attachment: +reload", K["KEY_R"], G.tacrp(G.IN_RELOAD), {K["KEY_R"]: "+reload"}, want=True)
case("knife with a grenade attachment: H is not its menu", K["KEY_H"], G.tacrp(G.IN_RELOAD), {K["KEY_R"]: "+reload"}, want=False)
case("not a TacRP weapon", K["KEY_H"], L.eval("{}"), want=False)
case("nothing in hand", K["KEY_H"], None, want=False)

print(f"{12 - len(fails)}/12")
sys.exit(1 if fails else 0)
