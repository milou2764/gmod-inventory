--[[
    engine.lua, continued: the core Panel (the C++ vgui panel: tree, position, size, docking, layout,
    painting order, a Label's text), surface / render / cam (handed to HOST), entities and players.
--]]
local H = HOST
local function newmeta(name, parent)
    local m = FindMetaTable(name) or {}
    m.MetaName = name
    m.__index = m
    if parent then setmetatable(m, { __index = FindMetaTable(parent) }) end
    RegisterMetaTable(name, m)
    return m
end

-- ---------------------------------------------------------------- the panel
local P = newmeta("Panel")
P.__tostring = function(p) return "Panel: [" .. tostring(p.__i and p.__i.class) .. "]" end
local PMT = { __index = P, __tostring = P.__tostring, MetaName = "Panel", __engine = true }
local ROOT
local order = 0

local function newpanel(class, parent)
    order = order + 1
    local p = setmetatable({ __panel = true, x = 0, y = 0 }, PMT)
    p.__i = { class = class, w = 64, h = 24, children = {}, visible = true, dock = 0, margin = { 0, 0, 0, 0 },
        padding = { 0, 0, 0, 0 }, dirty = true, z = 0, order = order, alpha = 255, text = "", font = "Default",
        fg = { 255, 255, 255, 255 }, bg = { 0, 0, 0, 0 }, align = 4, inset = { 0, 0 }, mouse = true, keyboard = true,
        name = class }
    if parent ~= false then
        local par = parent or ROOT
        if par then
            p.__i.parent = par
            table.insert(par.__i.children, p)
        end
    end
    return p
end

function P:IsValid() return self.__i ~= nil and not self.__i.removed end
function P:GetTable() return self end
function P:Prepare() end
function P:GetClassName() return self.__i.class end
function P:GetName() return self.__i.name end
function P:SetName(n) self.__i.name = n end
function P:Remove()
    local i = self.__i
    if not i or i.removed then return end
    if self.OnRemove then pcall(self.OnRemove, self) end
    for _, c in ipairs(i.children) do c:Remove() end
    i.removed = true
    local par = i.parent
    if par and par.__i then
        for k, c in ipairs(par.__i.children) do if c == self then table.remove(par.__i.children, k) break end end
        par.__i.dirty = true
    end
end
function P:SetParent(par)
    local i = self.__i
    if i.parent and i.parent.__i then
        for k, c in ipairs(i.parent.__i.children) do if c == self then table.remove(i.parent.__i.children, k) break end end
    end
    i.parent = par or ROOT
    if i.parent then table.insert(i.parent.__i.children, self) i.parent.__i.dirty = true end
end
function P:GetParent() return self.__i.parent end
function P:GetChildren() local t = {} for k, c in ipairs(self.__i.children) do t[k] = c end return t end
function P:GetChild(n) return self.__i.children[n + 1] end
function P:ChildCount() return #self.__i.children end
function P:HasChildren() return #self.__i.children > 0 end
function P:HasParent(p) local q = self.__i.parent while q do if q == p then return true end q = q.__i.parent end return false end
function P:IsOurChild(c) return c:HasParent(self) end
function P:Find(name) for _, c in ipairs(self.__i.children) do if c.__i.name == name then return c end end end
function P:Add(class) if type(class) == "table" then return vgui.CreateFromTable(class, self) end return vgui.Create(class, self) end
function P:Clear() for _, c in ipairs(self:GetChildren()) do c:Remove() end end

function P:SetPos(x, y) self.x, self.y = math.floor((x or 0) + 0.5), math.floor((y or 0) + 0.5) end
function P:GetPos() return self.x, self.y end
function P:SetSize(w, h)
    w, h = math.max(0, math.floor((w or 0) + 0.5)), math.max(0, math.floor((h or 0) + 0.5))
    local i = self.__i
    if w ~= i.w or h ~= i.h then i.w, i.h, i.dirty = w, h, true end
end
function P:GetSize() return self.__i.w, self.__i.h end
function P:GetWide() return self.__i.w end
function P:GetTall() return self.__i.h end
function P:GetBounds() return self.x, self.y, self.__i.w, self.__i.h end
function P:SetVisible(b) self.__i.visible = b and true or false end
function P:IsVisible() return self.__i.visible end
function P:Show() self.__i.visible = true end
function P:Hide() self.__i.visible = false end
function P:SetZPos(z) self.__i.z = z or 0 end
function P:GetZPos() return self.__i.z end
function P:MoveToFront() order = order + 1 self.__i.order = order end
function P:MoveToBack() self.__i.order = -order end
function P:MoveToAfter() end
function P:MoveToBefore() end
function P:SetDrawOnTop(b) self.__i.ontop = b end
function P:NoClipping(b) self.__i.noclip = b end
function P:SetPaintedManually(b) self.__i.manual = b end
function P:PaintManual() end
function P:SetAlpha(a) self.__i.alpha = a end
function P:GetAlpha() return self.__i.alpha end
function P:SetPaintBackgroundEnabled(b) self.__i.paintbg = b end
function P:SetPaintBorderEnabled() end
function P:SetMouseInputEnabled(b) self.__i.mouse = b end
function P:IsMouseInputEnabled() return self.__i.mouse end
function P:SetKeyboardInputEnabled(b) self.__i.keyboard = b end
function P:IsKeyboardInputEnabled() return self.__i.keyboard end
function P:MakePopup() self.__i.popup = true end
function P:IsPopup() return self.__i.popup end
function P:SetFocusTopLevel() end
function P:RequestFocus() end
function P:HasFocus() return false end
function P:HasHierarchicalFocus() return false end
function P:KillFocus() end
function P:SetCursor(c) self.__i.cursor = c end
function P:GetCursor() return self.__i.cursor end
function P:IsHovered() return false end
function P:IsChildHovered() return false end
function P:CursorPos() return -1000, -1000 end
P.LocalCursorPos = P.CursorPos
function P:MouseCapture() end
function P:SetEnabled(b) self.__i.disabled = not b end
function P:IsEnabled() return not self.__i.disabled end
function P:SetSelected(b) self.__i.selected = b end
function P:IsSelected() return self.__i.selected end
function P:SetWorldClicker() end
function P:SetTabPosition() end
function P:SetAllowNonAsciiCharacters() end
function P:SetSteamID() end
function P:SetPlayer() end
function P:SetFocusTopLevel() end
function P:SetRenderInScreenshots() end
function P:IsWorldClicker() return false end
function P:IsModal() return false end
function P:DoModal() end
function P:GetDockMargin() local m = self.__i.margin return m[1], m[2], m[3], m[4] end
function P:DockMargin(l, t, r, b) self.__i.margin = { l or 0, t or 0, r or 0, b or 0 } self:InvalidateParentLayout() end
function P:GetDockPadding() local m = self.__i.padding return m[1], m[2], m[3], m[4] end
function P:DockPadding(l, t, r, b) self.__i.padding = { l or 0, t or 0, r or 0, b or 0 } self.__i.dirty = true end
function P:Dock(d) self.__i.dock = d or 0 self:InvalidateParentLayout() end
function P:GetDock() return self.__i.dock end
function P:InvalidateParentLayout() local par = self.__i.parent if par and par.__i then par.__i.dirty = true end end
function P:InvalidateLayout(now) self.__i.dirty = true if now then ENGINE_LAYOUT(self, true) end end
function P:InvalidateChildren(rec) for _, c in ipairs(self.__i.children) do c.__i.dirty = true if rec then c:InvalidateChildren(true) end end self.__i.dirty = true end
function P:LocalToScreen(x, y)
    local p, ax, ay = self, x or 0, y or 0
    while p and p ~= ROOT do ax, ay = ax + p.x, ay + p.y p = p.__i.parent end
    return ax, ay
end
function P:ScreenToLocal(x, y) local ax, ay = self:LocalToScreen(0, 0) return x - ax, y - ay end
function P:SizeToChildren(sw, sh)
    local w, h = 0, 0
    for _, c in ipairs(self.__i.children) do
        if c.__i.visible then w = math.max(w, c.x + c.__i.w) h = math.max(h, c.y + c.__i.h) end
    end
    local pl, pt, pr, pb = self:GetDockPadding()
    self:SetSize(sw and w + pr or self.__i.w, sh and h + pb or self.__i.h)
end
function P:ChildrenSize()
    local w, h = 0, 0
    for _, c in ipairs(self.__i.children) do w = math.max(w, c.x + c.__i.w) h = math.max(h, c.y + c.__i.h) end
    return w, h
end
function P:GetChildrenInRect() return {} end
function P:IsMarkedForDeletion() return self.__i.removed end
function P:SetConVar() end
function P:SetSpawnIcon() end
function P:SetTooltipDelay() end
function P:SetUnderlineFont() end
function P:SetTextSelectionColors() end
function P:SetLineHeight() end
function P:SetMaximumCharCount() end
function P:SetVerticalScrollbarEnabled() end
function P:ResetAllFades() end
function P:InsertFade() end
function P:SetToFullHeight() end
function P:GotoTextEnd() end
function P:GotoTextStart() end
function P:SetCaretPos() end
function P:GetCaretPos() return 0 end
function P:SetDragParent() end
function P:SetHTML() end
function P:OpenURL() end
function P:RunJavascript() end
function P:AddFunction() end
function P:SetAllowLua() end
function P:SetScrollbars() end
function P:SetOpenLinksExternally() end
function P:IsLoading() return false end
function P:Refresh() end
function P:DrawDragHover() end

-- (a Label's text, drawn by the engine after the panel's Paint)
function P:SetText(t) self.__i.text = tostring(t or "") end
function P:GetText() return self.__i.text end
P.GetValue = function(self) return self.__i.value ~= nil and self.__i.value or self.__i.text end
function P:SetFontInternal(f) self.__i.font = f or "Default" end
function P:GetFont() return self.__i.font end
function P:SetFGColorEx(r, g, b, a) self.__i.fg = { r or 255, g or 255, b or 255, a or 255 } end
P.SetFGColor = P.SetFGColorEx
function P:GetFGColor() local c = self.__i.fg return Color(c[1], c[2], c[3], c[4]) end
function P:SetBGColorEx(r, g, b, a) self.__i.bg = { r or 0, g or 0, b or 0, a or 255 } end
P.SetBGColor = P.SetBGColorEx
function P:GetBGColor() local c = self.__i.bg return Color(c[1], c[2], c[3], c[4]) end
function P:SetContentAlignment(n) self.__i.align = n end
function P:SetTextInset(x, y) self.__i.inset = { x or 0, y or 0 } end
function P:GetTextInset() return self.__i.inset[1], self.__i.inset[2] end
function P:SetWrap(b) self.__i.wrap = b end
function P:GetWrap() return self.__i.wrap end
function P:SetExpensiveShadow(d, col) self.__i.shadow = d and d > 0 and { d, col } or nil end
function P:SetMultiline(b) self.__i.multiline = b end
function P:IsMultiline() return self.__i.multiline end
function P:SetEditable() end
function P:IsEditing() return false end
function P:SetDrawLanguageID() end
function P:SetDrawLanguageIDAtLeft() end
function P:GetTextSize()
    local w, h = H.textsize(self.__i.font, self.__i.text)
    return w, h
end
function P:GetContentSize()
    local w, h = self:GetTextSize()
    local ix, iy = self:GetTextInset()
    return w + ix, h + iy
end
function P:SizeToContents()
    local w, h = self:GetContentSize()
    self:SetSize(w, h)
end
function P:SizeToContentsX(add) local w = self:GetContentSize() self:SetWide(w + (add or 0)) end
function P:SizeToContentsY(add) local _, h = self:GetContentSize() self:SetTall(h + (add or 0)) end
function P:DrawTextEntryText(tc, hc, cc)
    local c = tc or Color(0, 0, 0)
    local ox, oy = ENGINE_ORIGIN()
    local w, h = H.textsize(self.__i.font, self.__i.text)
    H.text(self.__i.font, self.__i.text, ox + 3, oy + (self.__i.h - h) / 2, c.r, c.g, c.b, (c.a or 255) * ENGINE_ALPHA())
end
function P:DrawFilledRect() local c = self.__i.bg surface.SetDrawColor(c[1], c[2], c[3], c[4]) surface.DrawRect(0, 0, self.__i.w, self.__i.h) end
function P:DrawOutlinedRect() local c = self.__i.fg surface.SetDrawColor(c[1], c[2], c[3], c[4]) surface.DrawOutlinedRect(0, 0, self.__i.w, self.__i.h) end
function P:DrawSelections() end

-- ModelImage (a spawn icon's picture of its model)
function P:SetModel(m, skin, bg) self.__i.model = { m, skin or 0, bg or "" } end
function P:RebuildSpawnIcon() end
function P:RebuildSpawnIconEx() end

local CPP = { Panel = true, EditablePanel = true, Label = true, Button = true, TextEntry = true, RichText = true,
    HTML = true, DHTML_ = true, ModelImage = true, Frame = true, PanelList = true, ImagePanel = true, CheckButton = true,
    URLLabel = true, RadioButton = true, ScrollBar = true, Slider = true, Menu = true, MenuItem = true, AvatarImage = true,
    Awesomium = true }
VGUI_CREATEX = function(class, parent, name)
    local p = newpanel(class, parent)
    if name then p.__i.name = name end
    if class == "TextEntry" then p.__i.font = "DermaDefault" end
    return p
end
vgui = vgui or {}
vgui.Create = VGUI_CREATEX
function vgui.GetWorldPanel() return ROOT end
function vgui.GetHoveredPanel() return nil end
function vgui.GetKeyboardFocus() return nil end
function vgui.CursorVisible() return true end
function vgui.FocusedHasParent() return false end
function vgui.IsHoveringWorld() return false end
function vgui.GetAll() return {} end
function GetHUDPanel() return ROOT end
ROOT = newpanel("Panel", false)
ROOT.__i.w, ROOT.__i.h, ROOT.__i.name = SCREEN_W, SCREEN_H, "GModBase"
ENGINE_ROOT = ROOT

-- layout: the panel's own PerformLayout, then its docked children, then theirs
local function dockchildren(p)
    local i = p.__i
    local pl, pt, pr, pb = unpack(i.padding)
    local x0, y0, x1, y1 = pl, pt, i.w - pr, i.h - pb
    local fills = {}
    for _, c in ipairs(i.children) do
        local ci = c.__i
        if ci.visible and ci.dock ~= 0 then
            local ml, mt, mr, mb = unpack(ci.margin)
            if ci.dock == TOP then
                c:SetPos(x0 + ml, y0 + mt) c:SetSize(x1 - x0 - ml - mr, ci.h) y0 = y0 + ci.h + mt + mb
            elseif ci.dock == BOTTOM then
                c:SetPos(x0 + ml, y1 - ci.h - mb) c:SetSize(x1 - x0 - ml - mr, ci.h) y1 = y1 - ci.h - mt - mb
            elseif ci.dock == LEFT then
                c:SetPos(x0 + ml, y0 + mt) c:SetSize(ci.w, y1 - y0 - mt - mb) x0 = x0 + ci.w + ml + mr
            elseif ci.dock == RIGHT then
                c:SetPos(x1 - ci.w - mr, y0 + mt) c:SetSize(ci.w, y1 - y0 - mt - mb) x1 = x1 - ci.w - ml - mr
            elseif ci.dock == FILL then
                fills[#fills + 1] = c
            end
        end
    end
    for _, c in ipairs(fills) do
        local ml, mt, mr, mb = unpack(c.__i.margin)
        c:SetPos(x0 + ml, y0 + mt)
        c:SetSize(x1 - x0 - ml - mr, y1 - y0 - mt - mb)
    end
end
function ENGINE_LAYOUT(p, force)
    local i = p.__i
    if not i or i.removed or not i.visible then return end
    for _ = 1, 3 do
        if not (i.dirty or force) then break end
        i.dirty, force = false, false
        if p.PerformLayout then
            local ok, e = xpcall(p.PerformLayout, debug.traceback, p, i.w, i.h)
            if not ok then ErrorNoHalt(e) end
        end
        dockchildren(p)
    end
    for _, c in ipairs(p:GetChildren()) do ENGINE_LAYOUT(c) end
end
function ENGINE_THINK(p)
    local i = p.__i
    if not i or i.removed or not i.visible then return end
    for _, f in ipairs({ "Think", "AnimationThink" }) do
        if p[f] then local ok, e = xpcall(p[f], debug.traceback, p) if not ok then ErrorNoHalt(e) end end
    end
    for _, c in ipairs(p:GetChildren()) do ENGINE_THINK(c) end
end

-- painting: relative coordinates, the clip of the panel and its parents, the alpha of all of them
local ORIGIN = { 0, 0 }
local ALPHA = 1
function ENGINE_ORIGIN() return ORIGIN[1], ORIGIN[2] end
function ENGINE_ALPHA() return ALPHA end
local function sorted(children)
    local t = {}
    for k, c in ipairs(children) do t[k] = c end
    table.sort(t, function(a, b)
        local A, B = a.__i, b.__i
        if (A.ontop and 1 or 0) ~= (B.ontop and 1 or 0) then return not A.ontop end
        if A.z ~= B.z then return A.z < B.z end
        return A.order < B.order
    end)
    return t
end
local function labeltext(p)
    local i = p.__i
    if not i.text or i.text == "" then return end
    local w, h = H.textsize(i.font, i.text)
    local a = i.align or 4
    local col = (a - 1) % 3 -- 0 left, 1 centre, 2 right
    local row = a >= 7 and 0 or a >= 4 and 1 or 2 -- 0 top, 1 middle, 2 bottom
    local ix, iy = i.inset[1], i.inset[2]
    local x = col == 0 and ix or col == 1 and (i.w - w) / 2 or i.w - w - ix
    local y = row == 0 and iy or row == 1 and (i.h - h) / 2 or i.h - h - iy
    local c = i.fg
    if i.shadow then
        local sc = i.shadow[2] or Color(0, 0, 0, 190)
        H.text(i.font, i.text, ORIGIN[1] + x + i.shadow[1], ORIGIN[2] + y + i.shadow[1], sc.r, sc.g, sc.b, (sc.a or 255) * ALPHA)
    end
    H.text(i.font, i.text, ORIGIN[1] + x, ORIGIN[2] + y, c[1], c[2], c[3], c[4] * ALPHA)
end
local function paint(p, cx0, cy0, cx1, cy1, ax, ay, alpha)
    local i = p.__i
    if not i or i.removed or not i.visible or i.manual then return end
    local x, y = ax + p.x, ay + p.y
    local w, h = i.w, i.h
    local nx0, ny0, nx1, ny1 = cx0, cy0, cx1, cy1
    if not i.noclip then nx0, ny0, nx1, ny1 = math.max(cx0, x), math.max(cy0, y), math.min(cx1, x + w), math.min(cy1, y + h) end
    if nx1 <= nx0 or ny1 <= ny0 then return end
    alpha = alpha * (i.alpha or 255) / 255
    local oo1, oo2, oa = ORIGIN[1], ORIGIN[2], ALPHA
    ORIGIN[1], ORIGIN[2], ALPHA = x, y, alpha
    H.clip(nx0, ny0, nx1, ny1)
    if p.Paint then
        local ok, e = xpcall(p.Paint, debug.traceback, p, w, h)
        if not ok then ErrorNoHalt(e) end
    end
    H.clip(nx0, ny0, nx1, ny1)
    ORIGIN[1], ORIGIN[2] = x, y
    if CPP_LABEL[i.class] then labeltext(p) end
    if i.model and i.class == "ModelImage" then H.modelimage(i.model[1], i.model[2], i.model[3], x, y, w, h) end
    if i.class == "TextEntry" and not p.Paint then end
    for _, c in ipairs(sorted(i.children)) do paint(c, nx0, ny0, nx1, ny1, x, y, alpha) end
    if p.PaintOver then
        ORIGIN[1], ORIGIN[2], ALPHA = x, y, alpha
        H.clip(nx0, ny0, nx1, ny1)
        local ok, e = xpcall(p.PaintOver, debug.traceback, p, w, h)
        if not ok then ErrorNoHalt(e) end
    end
    ORIGIN[1], ORIGIN[2], ALPHA = oo1, oo2, oa
end
CPP_LABEL = { Label = true, Button = true, URLLabel = true }
function ENGINE_PAINT()
    paint(ROOT, 0, 0, SCREEN_W, SCREEN_H, 0, 0, 1)
end

-- ---------------------------------------------------------------- surface / draw / render / cam
surface = surface or {}
local S = { color = { 255, 255, 255, 255 }, text = { 255, 255, 255, 255 }, tx = 0, ty = 0, font = "Default", mat = nil, mult = 1 }
local function col(r, g, b, a)
    if type(r) == "table" then return { r.r or r[1] or 255, r.g or r[2] or 255, r.b or r[3] or 255, r.a or r[4] or 255 } end
    return { r or 255, g or 255, b or 255, a or 255 }
end
function surface.CreateFont(name, d) H.font(name, d.font or "Tahoma", d.size or 13, d.weight or 500, d.italic and true or false, d.extended and true or false) end
function surface.SetFont(f) S.font = f end
function surface.GetFont() return S.font end
function surface.GetTextSize(t) return H.textsize(S.font, tostring(t)) end
function surface.SetTextColor(r, g, b, a) S.text = col(r, g, b, a) end
function surface.SetTextPos(x, y) S.tx, S.ty = x, y end
function surface.GetTextPos() return S.tx, S.ty end
function surface.DrawText(t)
    t = tostring(t)
    local c = S.text
    H.text(S.font, t, ORIGIN[1] + S.tx, ORIGIN[2] + S.ty, c[1], c[2], c[3], c[4] * ALPHA * S.mult)
    local w = H.textsize(S.font, t)
    S.tx = S.tx + w
end
function surface.SetDrawColor(r, g, b, a) S.color = col(r, g, b, a) end
function surface.GetDrawColor() local c = S.color return Color(c[1], c[2], c[3], c[4]) end
function surface.SetAlphaMultiplier(m) S.mult = m end
function surface.GetAlphaMultiplier() return S.mult end
function surface.DrawRect(x, y, w, h)
    local c = S.color
    H.rect(ORIGIN[1] + x, ORIGIN[2] + y, w, h, c[1], c[2], c[3], c[4] * ALPHA * S.mult)
end
function surface.DrawOutlinedRect(x, y, w, h, t)
    local c = S.color
    H.outlined(ORIGIN[1] + x, ORIGIN[2] + y, w, h, t or 1, c[1], c[2], c[3], c[4] * ALPHA * S.mult)
end
function surface.DrawLine(x0, y0, x1, y1)
    local c = S.color
    H.line(ORIGIN[1] + x0, ORIGIN[2] + y0, ORIGIN[1] + x1, ORIGIN[2] + y1, c[1], c[2], c[3], c[4] * ALPHA * S.mult)
end
function surface.SetMaterial(m) S.mat = m and m.path end
local textures, ntex = {}, 0
function surface.GetTextureID(path) ntex = ntex + 1 textures[ntex] = path return ntex end
function surface.SetTexture(id) S.mat = textures[id] end
function surface.GetTextureSize(id) local w, h = H.material_size(textures[id] or "") return w or 1, h or 1 end
function surface.GetTextureNameByID(id) return textures[id] end
function surface.DrawTexturedRectUV(x, y, w, h, u0, v0, u1, v1)
    local c = S.color
    H.textured(S.mat or "", ORIGIN[1] + x, ORIGIN[2] + y, w, h, u0, v0, u1, v1, c[1], c[2], c[3], c[4] * ALPHA * S.mult)
end
function surface.DrawTexturedRect(x, y, w, h) surface.DrawTexturedRectUV(x, y, w, h, 0, 0, 1, 1) end
function surface.DrawTexturedRectRotated(x, y, w, h, rot) surface.DrawTexturedRectUV(x - w / 2, y - h / 2, w, h, 0, 0, 1, 1) end
function surface.DrawPoly(v)
    local c = S.color
    local flat = {}
    for _, p in ipairs(v) do flat[#flat + 1] = ORIGIN[1] + p.x flat[#flat + 1] = ORIGIN[2] + p.y end
    H.poly(flat, c[1], c[2], c[3], c[4] * ALPHA * S.mult)
end
function surface.DrawCircle(x, y, r, ...) end
function surface.PlaySound() end
function surface.ScreenWidth() return SCREEN_W end
function surface.ScreenHeight() return SCREEN_H end
function surface.DisableClipping() end
function surface.GetHUDTexture() return 0 end
function surface.GetPanelPaintState() return { translate_x = ORIGIN[1], translate_y = ORIGIN[2], scissor_enabled = true } end

render = render or {}
setmetatable(render, { __index = function() return function() end end })
local R = { mod = { 1, 1, 1 }, blend = 1 }
function render.SetScissorRect(x0, y0, x1, y1, on) if on then H.scissor(x0, y0, x1, y1) else H.scissor(0, 0, SCREEN_W, SCREEN_H) end end
function render.SetColorModulation(r, g, b) R.mod = { r, g, b } end
function render.GetColorModulation() return R.mod[1], R.mod[2], R.mod[3] end
function render.SetBlend(b) R.blend = b end
function render.GetBlend() return R.blend end
function render.GetLightColor() return Vector(1, 1, 1) end
function render.GetAmbientLightColor() return Vector(0.3, 0.3, 0.3) end
function render.ComputeLighting() return Vector(1, 1, 1) end
function render.GetDXLevel() return 95 end
function render.SupportsHDR() return true end
function render.SupportsPixelShaders_2_0() return true end
function render.GetViewSetup() return { origin = Vector(0, 0, 0), angles = Angle(0, 0, 0), fov = 90 } end
function render.GetRenderTarget() return nil end
function render.GetScreenEffectTexture() return GetRenderTarget("_rt_FullFrameFB") end
function render.UpdateScreenEffectTexture() end
function render.SetMaterial(m) S.rmat = m and m.path end
function render.DrawScreenQuad() H.textured(S.rmat or "", 0, 0, SCREEN_W, SCREEN_H, 0, 0, 1, 1, 255, 255, 255, 255) end
function render.DrawScreenQuadEx(x, y, w, h) H.textured(S.rmat or "", x, y, w, h, 0, 0, 1, 1, 255, 255, 255, 255) end
function render.ResetModelLighting(r, g, b) H.light_ambient(r or 0, g or 0, b or 0) end
function render.SetModelLighting(dir, r, g, b) H.light_dir(dir, r or 0, g or 0, b or 0) end
function render.ReadPixel() return 0, 0, 0, 0 end
cam = cam or {}
local in3d = 0
-- (the engine's cam.Start / cam.End; GMod's Lua builds Start3D / Start2D on them: extensions/client/render.lua)
local camstack = {}
function cam.Start(t)
    t = t or {}
    local is3d = t.type == "3D"
    camstack[#camstack + 1] = is3d
    if is3d then
        in3d = in3d + 1
        local pos, ang = t.origin or EyePos(), t.angles or EyeAngles()
        local o = t.ortho
        H.begin3d(pos.x, pos.y, pos.z, ang.p, ang.y, ang.r, t.fov or 90, t.x or 0, t.y or 0, t.w or SCREEN_W,
            t.h or SCREEN_H, t.znear or 5, t.zfar or 30000, o and o.left, o and o.right, o and o.top, o and o.bottom)
    end
end
function cam.End()
    local is3d = table.remove(camstack)
    if is3d then in3d = math.max(0, in3d - 1) H.end3d() end
end
function cam.Start3D(pos, ang, fov, x, y, w, h, zn, zf)
    cam.Start({ type = "3D", origin = pos, angles = ang, fov = fov, x = x, y = y, w = w, h = h, znear = zn, zfar = zf })
end
function cam.End3D() cam.End() end
function cam.Start2D() cam.Start({ type = "2D" }) end
function cam.End2D() cam.End() end
function cam.Start3D2D() end
function cam.End3D2D() end
function cam.IgnoreZ() end
function cam.PushModelMatrix() end
function cam.PopModelMatrix() end
function cam.GetModelMatrix() return Matrix() end
function cam.ApplyShake() end
function ENGINE_IN3D() return in3d > 0 end
function ENGINE_COLORMOD() return R.mod[1], R.mod[2], R.mod[3], R.blend end
