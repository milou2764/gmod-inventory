-- Touche d'ouverture de l'inventaire, enregistrée dans data/advinv/keybinds.txt.
local KEYBINDS_FILE = "advinv/keybinds.txt"

AdvInv.keybinds = AdvInv.keybinds or {}

if AdvInv.keybinds.inventory == nil then
    local saved = file.Read(KEYBINDS_FILE, "DATA")
    local tab = saved and util.JSONToTable(saved)
    if tab and tab.inventory then
        AdvInv.keybinds.inventory = tab.inventory
    end
end

function AdvInv.InventoryKey()
    return (AdvInv.keybinds and AdvInv.keybinds.inventory) or KEY_I
end

hook.Add("PopulateToolMenu", "AdvInv_Keybind", function()
    spawnmenu.AddToolMenuOption(
        "Options",
        "Advanced Inventory",
        "advinv_keybind",
        AdvInv.L("options_title"),
        "",
        "",
        function(panel)
            panel:ClearControls()
            panel:Help(AdvInv.L("options_key"))
            local binder = vgui.Create("AdvInvBinder")
            binder:SetValue(AdvInv.InventoryKey())
            binder.OnChange = function(_, val)
                AdvInv.keybinds = AdvInv.keybinds or {}
                AdvInv.keybinds.inventory = val
                file.CreateDir("advinv")
                file.Write(KEYBINDS_FILE, util.TableToJSON(AdvInv.keybinds))
            end
            panel:AddItem(binder)
        end
    )
end)

-- Both keys in a window of their own, for servers that keep the spawn menu to admins (Z-City's Q
-- menu opens it: cl_zcity.lua): advinv_keys in the console.
concommand.Add("advinv_keys", function()
    local f = vgui.Create("DFrame")
    f:SetTitle(AdvInv.L("options_title"))
    f:SetSize(360, 166)
    f:Center()
    f:MakePopup()
    local keys = {
        { "inventory", "options_key", AdvInv.InventoryKey() },
        { "pickup", "options_pickup_key", AdvInv.PickupKey and AdvInv.PickupKey() or KEY_NONE },
    }
    for k, row in ipairs(keys) do
        local y = 32 + (k - 1) * 64
        local label = vgui.Create("DLabel", f)
        label:SetPos(10, y)
        label:SetSize(340, 20)
        label:SetText(AdvInv.L(row[2]))
        local binder = vgui.Create("DBinder", f)
        binder:SetPos(10, y + 22)
        binder:SetSize(340, 30)
        binder:SetValue(row[3])
        binder.OnChange = function(_, val)
            AdvInv.keybinds = AdvInv.keybinds or {}
            AdvInv.keybinds[row[1]] = val
            file.CreateDir("advinv")
            file.Write(KEYBINDS_FILE, util.TableToJSON(AdvInv.keybinds))
        end
    end
end, nil, "Advanced Inventory System: the keys that open the inventory and pick up what is looked at")
