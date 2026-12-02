"""Offline render of Garry's Mod GUIs (AIS's inventory window...) without the game (dev tool, not in the .gma).

The GUI's own Lua runs, unchanged, in LuaJIT (lupa): GMod's includes, Derma controls and default skin
(garrysmod/lua), then AIS and its installed extensions, as the client loads them. engine*.lua stand in
for the C++ engine (panels and their layout, drawing, entities); this file paints what they draw:
rectangles, the skin's and the materials' textures, text in the fonts the game uses, 3D panels (models
posed and lit as the game draws them, through mdl_render), blur over what is behind. A scenario (Lua)
sets the scene up: the local player, his items, the window to open.

    python render_gui.py <scenario.lua> <out.png> [--size 1920x1080] [--bg image] [--frames 8]

GMod's syntax (!=, &&, ||, !, //, /* */, continue) is translated (gmodlua.py). Downloaded addons' Lua
is never run: only GMod's and AIS's.
"""
import base64
import hashlib
import json
import math
import struct
import sys
import zlib
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

HERE = Path(__file__).resolve().parent
TOOLS = HERE.parent
# models and materials as the game mounts them: its addons folders (not the extracted test addons of
# C:/gmod-test: one of them replaces HL2's health vial by bread); more with --mount <folder>[;...]; read
# when mdl_render is imported
if not __import__("os").environ.get("MDL_EXTRA_DIRS"):
    _dirs = [d for d in sorted((TOOLS.parents[1]).iterdir())
             if d.is_dir() and ((d / "models").is_dir() or (d / "materials").is_dir())]
    if "--mount" in sys.argv:
        _dirs += [Path(p) for p in sys.argv[sys.argv.index("--mount") + 1].split(";") if p]
    __import__("os").environ["MDL_EXTRA_DIRS"] = __import__("os").pathsep.join(str(d) for d in _dirs)
sys.path.insert(0, str(TOOLS))
sys.path.insert(0, str(HERE))
import mdl_render as mr  # noqa: E402
import refbody  # noqa: E402
import anim0  # noqa: E402
import mount_check  # noqa: E402
import anims  # noqa: E402
from gmodlua import translate  # noqa: E402

GAME = TOOLS.parents[2]  # garrysmod
DEBUG3D = bool(__import__("os").environ.get("GUI_DEBUG3D"))
AIS = TOOLS.parent
WINFONTS = Path(r"C:\Windows\Fonts")
GMODFONTS = GAME / "resource" / "fonts"


def lua_roots():
    """Where include() looks: AIS, its extensions, GMod's own lua (never other addons')."""
    roots = [AIS / "lua"]
    for d in sorted((GAME / "addons").glob("advinv-ext-*")):
        if (d / "lua").is_dir():
            roots.append(d / "lua")
    roots.append(GAME / "lua")
    return roots


# ---------------------------------------------------------------- fonts
FONT_FILES = {
    "tahoma": ("tahoma.ttf", "tahomabd.ttf"), "verdana": ("verdana.ttf", "verdanab.ttf"),
    "arial": ("arial.ttf", "arialbd.ttf"), "trebuchet ms": ("trebuc.ttf", "trebucbd.ttf"),
    "courier new": ("cour.ttf", "courbd.ttf"), "consolas": ("consola.ttf", "consolab.ttf"),
    "lucida console": ("lucon.ttf", "lucon.ttf"), "marlett": ("marlett.ttf", "marlett.ttf"),
    "segoe ui": ("segoeui.ttf", "segoeuib.ttf"), "calibri": ("calibri.ttf", "calibrib.ttf"),
    "impact": ("impact.ttf", "impact.ttf"), "comic sans ms": ("comic.ttf", "comicbd.ttf"),
}
GMOD_FONTS = {
    "roboto": ("Roboto-Regular.ttf", "Roboto-Bold.ttf"), "roboto bold": ("Roboto-Bold.ttf", "Roboto-Bold.ttf"),
    "roboto medium": ("Roboto-Medium.ttf", "Roboto-Bold.ttf"), "roboto light": ("Roboto-Light.ttf", "Roboto-Regular.ttf"),
    "roboto black": ("Roboto-Black.ttf", "Roboto-Black.ttf"), "roboto condensed": ("Roboto-Condensed.ttf", "Roboto-BoldCondensed.ttf"),
    "roboto thin": ("Roboto-Thin.ttf", "Roboto-Regular.ttf"), "coolvetica": ("coolvetica.ttf", "coolvetica.ttf"),
    "akbar": ("akbar.ttf", "akbar.ttf"),
}
# the engine's own fonts (resource/ClientScheme.res), as GMod defines them on Windows
ENGINE_FONTS = {
    "Default": ("Verdana", 12, 0), "DefaultSmall": ("Verdana", 11, 0), "DefaultBold": ("Verdana", 12, 700),
    "DermaDefault": ("Tahoma", 13, 500), "DermaDefaultBold": ("Tahoma", 13, 800), "DermaLarge": ("Roboto", 32, 500),
    "Marlett": ("Marlett", 13, 0), "Trebuchet18": ("Trebuchet MS", 18, 900), "Trebuchet24": ("Trebuchet MS", 24, 900),
    "HudHintTextLarge": ("Verdana", 14, 1000), "HudHintTextSmall": ("Verdana", 11, 0), "ChatFont": ("Verdana", 17, 700),
    "TargetID": ("Trebuchet MS", 24, 900), "TargetIDSmall": ("Trebuchet MS", 18, 900), "BudgetLabel": ("Courier New", 14, 400),
    "DebugFixed": ("Courier New", 14, 400), "DefaultFixed": ("Lucida Console", 10, 0), "GModNotify": ("Arial", 20, 1000),
    "CenterPrintText": ("Trebuchet MS", 18, 900), "ScoreboardDefault": ("Roboto", 22, 800), "HudSelectionText": ("Verdana", 8, 700),
    "CloseCaption_Normal": ("Tahoma", 26, 500), "DermaDefaultItalic": ("Tahoma", 13, 500),
}


class Fonts:
    def __init__(self):
        self.spec, self.cache = dict(ENGINE_FONTS), {}

    def define(self, name, family, size, weight):
        self.spec[name] = (family, size, weight)
        self.cache.pop(name, None)

    def file(self, family, weight):
        f = family.lower().strip()
        bold = weight >= 600
        for table, root in ((GMOD_FONTS, GMODFONTS), (FONT_FILES, WINFONTS)):
            if f in table:
                p = root / table[f][1 if bold else 0]
                if p.exists():
                    return p
        for root in (GMODFONTS, WINFONTS):  # (a file named like the family)
            for cand in root.glob(f.replace(" ", "") + "*.ttf"):
                return cand
        return WINFONTS / ("tahomabd.ttf" if bold else "tahoma.ttf")

    def get(self, name):
        if name in self.cache:
            return self.cache[name]
        family, size, weight = self.spec.get(name, self.spec["Default"])
        path = str(self.file(family, weight))
        # GMod's size is the font's height (a Windows cell): the em size that gives it
        probe = ImageFont.truetype(path, 100)
        a, d = probe.getmetrics()
        em = max(1, int(round(size * 100 / max(a + d, 1))))
        font = ImageFont.truetype(path, em)
        self.cache[name] = font
        return font


# ---------------------------------------------------------------- the painter
class Painter:
    def __init__(self, w, h, bg=None):
        self.W, self.H = w, h
        if bg:
            self.img = Image.open(bg).convert("RGBA").resize((w, h))
        else:
            g = np.linspace(0, 1, h)[:, None, None]
            top, bottom = np.array([86, 96, 104]), np.array([44, 48, 52])
            arr = (top * (1 - g) + bottom * g) * np.ones((1, w, 1))
            self.img = Image.fromarray(np.dstack([arr, np.full((h, w), 255)]).astype(np.uint8), "RGBA")
        self.bg = self.img.copy()
        self.dry = False  # (a warm-up paint: the Lua runs, no mesh is drawn)
        self.clipr = (0, 0, w, h)
        self.sciss = (0, 0, w, h)
        self.fonts = Fonts()
        self.tex = {}
        self.scene = None

    def region(self, x, y, w, h):
        cx0, cy0, cx1, cy1 = self.clipr
        sx0, sy0, sx1, sy1 = self.sciss
        x0, y0 = max(int(math.floor(x)), cx0, sx0, 0), max(int(math.floor(y)), cy0, sy0, 0)
        x1, y1 = min(int(math.ceil(x + w)), cx1, sx1, self.W), min(int(math.ceil(y + h)), cy1, sy1, self.H)
        return (x0, y0, x1, y1) if x1 > x0 and y1 > y0 else None

    def paste(self, layer, x, y):
        """An RGBA layer whose top left is at (x, y), cut to the clip, blended."""
        r = self.region(x, y, layer.width, layer.height)
        if not r:
            return
        x0, y0, x1, y1 = r
        part = layer.crop((x0 - int(math.floor(x)), y0 - int(math.floor(y)), x1 - int(math.floor(x)), y1 - int(math.floor(y))))
        self.img.alpha_composite(part, (x0, y0))

    def rect(self, x, y, w, h, r, g, b, a):
        if a <= 0 or w <= 0 or h <= 0:
            return
        reg = self.region(x, y, w, h)
        if not reg:
            return
        x0, y0, x1, y1 = reg
        self.img.alpha_composite(Image.new("RGBA", (x1 - x0, y1 - y0), (int(r), int(g), int(b), int(min(a, 255)))), (x0, y0))

    def outlined(self, x, y, w, h, t, r, g, b, a):
        t = max(1, int(t))
        self.rect(x, y, w, t, r, g, b, a)
        self.rect(x, y + h - t, w, t, r, g, b, a)
        self.rect(x, y + t, t, h - 2 * t, r, g, b, a)
        self.rect(x + w - t, y + t, t, h - 2 * t, r, g, b, a)

    def line(self, x0, y0, x1, y1, r, g, b, a):
        layer = Image.new("RGBA", (self.W, self.H), (0, 0, 0, 0))
        ImageDraw.Draw(layer).line([(x0, y0), (x1, y1)], fill=(int(r), int(g), int(b), int(min(a, 255))))
        self.paste(layer, 0, 0)

    def poly(self, flat, r, g, b, a):
        pts = [(flat[k], flat[k + 1]) for k in range(1, len(flat) + 1, 2)]
        if len(pts) < 3:
            return
        layer = Image.new("RGBA", (self.W, self.H), (0, 0, 0, 0))
        ImageDraw.Draw(layer).polygon(pts, fill=(int(r), int(g), int(b), int(min(a, 255))))
        self.paste(layer, 0, 0)

    def texture(self, path):
        """A material's image (PNG, or a VMT's base texture), RGBA, or None."""
        if path in self.tex:
            return self.tex[path]
        img = None
        p = path.replace("\\", "/").lower()
        if p.endswith(".png") or p.endswith(".jpg"):
            data = mr.vpk_read("materials/" + p)
            loose = GAME / "materials" / p
            if data is None and loose.exists():
                data = loose.read_bytes()
            if data:
                import io
                img = Image.open(io.BytesIO(data)).convert("RGBA")
        else:
            base = p[:-4] if p.endswith(".vmt") else p
            img, _tr, _at = mr.material([""], base)
            if img is None:
                img = mr.vtf_image(base)
        self.tex[path] = img
        return img

    def texel(self, path, x, y):
        img = self.texture(path)
        if img is None:
            return 255, 255, 255, 255
        x, y = min(max(int(x), 0), img.width - 1), min(max(int(y), 0), img.height - 1)
        return tuple(int(v) for v in img.getpixel((x, y)))

    def material_size(self, path):
        if path.lower().startswith("pp/") or path.lower().startswith("!"):
            return 1, 1, True
        img = self.texture(path)
        return (img.width, img.height, True) if img is not None else (1, 1, False)

    def textured(self, path, x, y, w, h, u0, v0, u1, v1, r, g, b, a):
        if w <= 0 or h <= 0 or a <= 0:
            return
        low = path.lower()
        if low.startswith("pp/blurscreen") or low.startswith("pp/bokehblur"):  # (what is behind, blurred)
            reg = self.region(x, y, w, h)
            if reg:
                part = self.img.crop(reg).filter(ImageFilter.GaussianBlur(6))
                self.img.paste(part, reg[:2])
            return
        img = self.texture(path)
        if img is None:
            return
        tw, th = img.size
        box = (u0 * tw, v0 * th, u1 * tw, v1 * th)
        if box[2] < box[0] or box[3] < box[1]:  # (flipped UVs)
            src = img.transpose(Image.FLIP_LEFT_RIGHT) if box[2] < box[0] else img
            src = src.transpose(Image.FLIP_TOP_BOTTOM) if box[3] < box[1] else src
            box = (min(box[0], box[2]), min(box[1], box[3]), max(box[0], box[2]), max(box[1], box[3]))
            img = src
        piece = img.crop(tuple(int(round(v)) for v in box)) if box[2] - box[0] >= 1 and box[3] - box[1] >= 1 else img
        piece = piece.resize((max(1, int(round(w))), max(1, int(round(h)))), Image.BILINEAR)
        arr = np.asarray(piece).astype(np.float32)
        arr[..., :3] *= np.array([r, g, b], dtype=np.float32) / 255
        arr[..., 3] *= min(a, 255) / 255
        self.paste(Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8), "RGBA"), x, y)

    def textsize(self, font, text):
        f = self.fonts.get(font)
        if not text:
            a, d = f.getmetrics()
            return 0, a + d
        a, d = f.getmetrics()
        return int(math.ceil(f.getlength(text))), a + d

    def text(self, font, text, x, y, r, g, b, a):
        if not text or a <= 0:
            return
        f = self.fonts.get(font)
        w, h = self.textsize(font, text)
        layer = Image.new("RGBA", (w + 4, h + 4), (0, 0, 0, 0))
        ImageDraw.Draw(layer).text((0, 0), text, font=f, fill=(int(r), int(g), int(b), int(min(a, 255))), anchor="la")
        self.paste(layer, x, y)

    def clip(self, x0, y0, x1, y1):
        self.clipr = (int(x0), int(y0), int(x1), int(y1))

    def scissor(self, x0, y0, x1, y1):
        self.sciss = (int(x0), int(y0), int(x1), int(y1))

    # ---------------------------------------------------------------- 3D panels
    def begin3d(self, px, py, pz, p, yw, rl, fov, x, y, w, h, zn, zf, ol=None, orr=None, ot=None, ob=None):
        ortho = (ol, orr, ot, ob) if ol is not None else None
        self.scene = {"cam": (np.array([px, py, pz]), (p, yw, rl), fov, x, y, w, h, zn), "meshes": [], "ortho": ortho}

    def draw_model(self, model, bg, skin, hidden, flat, r, g, b, a, rmul):
        if self.scene is None or self.dry:
            return
        key = model.lower()
        old = mr.BODYGROUPS.get(key)
        mr.BODYGROUPS[key] = {int(k): int(v) for k, v in bg.items()}
        try:
            pos, nrm, uv, tris, mats = mr.load_model(model)
        finally:
            if old is None:
                mr.BODYGROUPS.pop(key, None)
            else:
                mr.BODYGROUPS[key] = old
        hid = {int(v) for v in hidden.values()} if hidden is not None else set()
        bind = [b_["world"] for b_ in refbody.bones(model)]
        vals = [flat[k] for k in range(1, len(flat) + 1)]
        n = len(vals) // 12
        K = np.zeros((max(n, len(bind)), 4, 4))
        for k in range(len(bind)):
            M = np.eye(4)
            if k < n:
                M[:3, :] = np.array(vals[k * 12:k * 12 + 12]).reshape(3, 4)
            K[k] = M @ np.linalg.inv(bind[k])
        if rmul is not None:
            R = np.eye(4)
            R[:3, :] = np.array([rmul[k] for k in range(1, 13)]).reshape(3, 4)
            pos = (np.c_[pos, np.ones(len(pos))] @ R.T)[:, :3]
        B, Wt = mount_check.vertex_weights(model)
        h_ = np.c_[pos, np.ones(len(pos))]
        P, N = np.zeros_like(pos), np.zeros_like(nrm)
        for j in range(3):
            Kj = K[B[:, j]]
            P += Wt[:, j, None] * np.einsum("nij,nj->ni", Kj, h_)[:, :3]
            N += Wt[:, j, None] * np.einsum("nij,nj->ni", np.linalg.inv(Kj[:, :3, :3]).transpose(0, 2, 1), nrm)
        N /= np.linalg.norm(N, axis=1, keepdims=True) + 1e-9
        keep = [t for t in tris if t[3] not in hid and (t[3] >= len(mats) or mats[t[3]][0] is not None or True)]
        if DEBUG3D and keep:
            used = sorted({t[k] for t in keep for k in range(3)})
            print(f"[3d]   draw {model.split('/')[-1]} bg {dict(mr.BODYGROUPS.get(key, {}) or {})} hidden {sorted(hid)} "
                  f"verts {len(used)} center {np.round(P[used].mean(0), 1)} min {np.round(P[used].min(0), 1)} max {np.round(P[used].max(0), 1)}", flush=True)
        # render.SetColorModulation: the textures multiplied by the colour (a flat colour where none loads)
        if (r, g, b) != (1, 1, 1) and r is not None:
            tint = (float(r), float(g), float(b))
            mats = [(Image.fromarray(np.clip(np.asarray((img or Image.new("RGB", (4, 4), (200, 200, 200))).convert("RGBA"))
                                             * np.array(tint + (1.0,)), 0, 255).astype(np.uint8), "RGBA"), tr, at)
                    for img, tr, at in mats]
        self.scene["meshes"].append((P, N, uv, keep, mats))

    def light_ambient(self, *a):
        pass

    def light_dir(self, *a):
        pass

    def end3d(self):
        sc, self.scene = self.scene, None
        if not sc or not sc["meshes"]:
            return
        cam, (p, yw, rl), fov, x, y, w, h, zn = sc["cam"]
        w, h = int(w), int(h)
        if w <= 0 or h <= 0:
            return
        # (Source's basis of an angle)
        sp, cp = math.sin(math.radians(p)), math.cos(math.radians(p))
        sy, cy = math.sin(math.radians(yw)), math.cos(math.radians(yw))
        sr, cr = math.sin(math.radians(rl)), math.cos(math.radians(rl))
        fwd = np.array([cp * cy, cp * sy, -sp])
        right = np.array([-sr * sp * cy + cr * sy, -sr * sp * sy - cr * cy, -sr * cp])
        up = np.array([cr * sp * cy + sr * sy, cr * sp * sy - sr * cy, cr * cp])
        # (a panel's camera: the fov is its horizontal one, as AIS's framing counts it)
        half = math.radians(fov) / 2
        scale = (w / 2) / math.tan(half)
        Ps, Ns, UVs, Ts, Ms = [], [], [], [], []
        off_v, off_m = 0, 0
        for P, N, uv, tris, mats in sc["meshes"]:
            Ps.append(P)
            Ns.append(N)
            UVs.append(uv)
            Ts += [(a + off_v, b + off_v, c + off_v, t + off_m) for a, b, c, t in tris]
            Ms += list(mats)
            off_v += len(P)
            off_m += len(mats)
        P, N, uv = np.concatenate(Ps), np.concatenate(Ns), np.concatenate(UVs)
        rel = P - cam
        xc, yc, zc = rel @ right, rel @ up, rel @ fwd
        if sc.get("ortho"):  # (an orthographic camera: the view's extents in units, top above)
            ol, orr, ot, ob = sc["ortho"]
            sx = (xc - ol) / max(orr - ol, 1e-6) * w
            sy_ = h / 2 - (yc - (ot + ob) / 2) * h / max(abs(ob - ot), 1e-6)
        else:
            with np.errstate(divide="ignore", invalid="ignore"):
                sx = w / 2 + (xc / zc) * scale
                sy_ = h / 2 - (yc / zc) * scale
        if DEBUG3D:
            ok = zc > zn
            print(f"[3d] cam {np.round(cam, 1)} ang {(round(p, 1), round(yw, 1), round(rl, 1))} fov {fov} view {x},{y} {w}x{h}"
                  f" | {len(sc['meshes'])} meshes, {len(P)} verts, z {zc.min():.1f}..{zc.max():.1f}"
                  f" | screen x {sx[ok].min() if ok.any() else 0:.0f}..{sx[ok].max() if ok.any() else 0:.0f}"
                  f" y {sy_[ok].min() if ok.any() else 0:.0f}..{sy_[ok].max() if ok.any() else 0:.0f}", flush=True)
        img = mr._fill(sx, sy_, zc, max(zn, 0.5), N, uv, Ts, Ms, -fwd, right, w, h)
        self.paste(img, x, y)

    def modelimage(self, model, skin, bg, x, y, w, h):
        """A spawn icon: the game's cached picture of the model, else the model framed and rendered."""
        if self.dry:
            return
        base = model[:-4] if model.lower().endswith(".mdl") else model
        cand = GAME / "materials" / "spawnicons" / (base + ".png")
        img = None
        if cand.exists():
            img = Image.open(cand).convert("RGBA")
        else:
            try:
                pos, nrm, uv, tris, mats = mr.load_model(model)
                if len(pos):
                    img = mr.rasterize(pos, nrm, uv, tris, mats, 225.0, 15.0, pos, size=max(64, int(w)))
            except Exception:  # noqa: BLE001
                img = None
        if img is not None:
            self.paste(img.resize((max(1, int(w)), max(1, int(h)))), x, y)


# ---------------------------------------------------------------- the host Lua calls
class Host:
    def __init__(self, L, painter):
        self.L, self.p = L, painter
        self.roots = lua_roots()
        self.src = {}
        self.info = {}
        self.logs = []

    def log(self, s):
        s = str(s)
        self.logs.append(s)
        if s.startswith("[error]"):
            print(s[:1500], flush=True)

    def resolve(self, name, d):
        name = str(name).replace("\\", "/")
        if d:
            cand = Path(str(d)) / name
            if cand.is_file():
                return str(cand)
        for r in self.roots:
            cand = r / name
            if cand.is_file():
                return str(cand)
        return None

    def source(self, path):
        if path not in self.src:
            self.src[path] = translate(Path(path).read_text(encoding="utf-8", errors="replace"))
        return self.src[path]

    def model_exists(self, m):
        m = str(m)
        return bool(m) and m.lower().endswith(".mdl") and mr.vpk_read(m) is not None

    def model_info(self, model):
        model = str(model)
        if model in self.info:
            return self.info[model]
        d = mr.vpk_read(model) if self.model_exists(model) else None
        if d is None:
            self.info[model] = None
            return None
        i = lambda o: struct.unpack_from("<i", d, o)[0]  # noqa: E731
        bones = refbody.bones(model)
        rest = anim0.rest_bones(model)
        parts = []
        for b in range(i(232)):
            bo = i(236) + b * 16
            subs = [mr.cstr(d, bo + i(bo + 12) + s * 148).lower() for s in range(i(bo + 4))]
            parts.append({"name": mr.cstr(d, bo + i(bo)).strip(), "count": len(subs), "submodels": subs})
        try:
            seq_acts = anims.sequences(model)
        except Exception:  # noqa: BLE001
            seq_acts = []
        seqs, acts = [s for s, _a in seq_acts], [a for _s, a in seq_acts]
        mins = struct.unpack_from("<3f", d, 104) if len(d) > 128 else (-16, -16, 0)
        maxs = struct.unpack_from("<3f", d, 116) if len(d) > 128 else (16, 16, 72)
        L = self.L
        out = L.table_from({
            "names": L.table_from([b["name"] for b in bones]),
            "parents": L.table_from([int(b["parent"]) for b in bones]),
            "restflat": L.table_from([L.table_from([float(x) for x in np.asarray(rest[k]).reshape(-1)]) for k in range(len(bones))]),
            "bodyparts": L.table_from([L.table_from({"name": p["name"], "count": p["count"], "submodels": L.table_from(p["submodels"])}) for p in parts]),
            "sequences": L.table_from(seqs),
            "activities": L.table_from(acts),
            "skins": max(1, i(224)) if len(d) > 228 else 1,
            "bounds": L.table_from([float(v) for v in (*mins, *maxs)]),
        })
        self.info[model] = out
        return out

    def pose(self, model, seq, cycle):
        """A sequence's pose at the frame of the cycle (0..1): bone -> model matrices, flat rows, or None."""
        model, seq = str(model), str(seq)
        n = anims.frames(model, seq)
        w = anims.pose(model, seq, int(float(cycle or 0) * max(n - 1, 0)))
        if w is None:
            return None
        return self.L.table_from([self.L.table_from([float(x) for x in np.asarray(m).reshape(-1)]) for m in w])

    # (painting: the Painter's)
    def __getattr__(self, k):
        return getattr(self.p, k)

    def font(self, name, family, size, weight, italic, extended):
        self.p.fonts.define(str(name), str(family), float(size), int(weight or 500))

    def tojson(self, t, pretty):
        def conv(v):
            if hasattr(v, "items") and not isinstance(v, (str, bytes)):
                keys = list(v.keys())
                if keys and all(isinstance(k, (int, float)) for k in keys) and sorted(keys) == list(range(1, len(keys) + 1)):
                    return [conv(v[k]) for k in sorted(keys)]
                return {str(k): conv(x) for k, x in v.items()}
            return v
        return json.dumps(conv(t), indent=1 if pretty else None)

    def fromjson(self, s):
        try:
            data = json.loads(str(s))
        except Exception:  # noqa: BLE001
            return None
        def conv(v):
            if isinstance(v, dict):
                return self.L.table_from({k: conv(x) for k, x in v.items()})
            if isinstance(v, list):
                return self.L.table_from([conv(x) for x in v])
            return v
        return conv(data)

    def b64e(self, s):
        return base64.b64encode(s.encode("latin-1") if isinstance(s, str) else bytes(s)).decode()

    def b64d(self, s):
        """(raw bytes: a Lua string as they are)"""
        try:
            return base64.b64decode(str(s))
        except Exception:  # noqa: BLE001
            return None

    def decompress(self, b64):
        """util.Decompress: GMod's LZMA (5 bytes of properties, 8 of size, the stream)."""
        # (raw LZMA1 up to the header's size, as the game reads it: AIS's packed data states its real
        # size and still ends with an end marker, which FORMAT_ALONE refuses; fits_compat_io.py reads it so)
        import lzma
        try:
            z = base64.b64decode(str(b64))
            d, dict_size, size = z[0], struct.unpack_from("<I", z, 1)[0], struct.unpack_from("<Q", z, 5)[0]
            dec = lzma.LZMADecompressor(format=lzma.FORMAT_RAW, filters=[
                {"id": lzma.FILTER_LZMA1, "lc": d % 9, "lp": (d // 9) % 5, "pb": d // 45, "dict_size": dict_size}])
            return dec.decompress(z[13:], max_length=size) if size != 2 ** 64 - 1 else dec.decompress(z[13:])
        except Exception:  # noqa: BLE001
            return None

    def crc(self, s):
        return zlib.crc32(str(s).encode("latin-1", "replace"))

    def sha256(self, s):
        return hashlib.sha256(str(s).encode("utf-8")).hexdigest()

    def md5(self, s):
        return hashlib.md5(str(s).encode("utf-8")).hexdigest()

    def file_exists(self, p, where):
        p, where = str(p), str(where).upper()
        if where in ("LUA", "LCL", "LSV"):
            return self.resolve(p, "") is not None
        if where in ("GAME", "MOD", "THIRDPARTY"):
            return mr.vpk_read(p) is not None or (GAME / p).exists()
        return False  # (DATA: the user's saved settings are not read)

    def file_read(self, p, where):
        p, where = str(p), str(where).upper()
        if where in ("LUA", "LCL", "LSV"):
            r = self.resolve(p, "")
            return Path(r).read_text(encoding="utf-8", errors="replace") if r else None
        if where in ("GAME", "MOD"):
            d = mr.vpk_read(p)
            return d.decode("latin-1") if d else None
        return None

    def file_find(self, p, where):
        return self.L.table_from([]), self.L.table_from([])


def boot(L, host):
    """GMod's client Lua, then AIS and its extensions, as the game loads them."""
    for f in ("engine.lua", "engine_panel.lua", "engine_entity.lua"):
        L.execute((HERE / f).read_text(encoding="utf-8"))
    run = L.globals().ENGINE_RUN
    for rel in ("includes/init.lua", "derma/init.lua", "includes/vgui_base.lua", "skins/default.lua"):
        path = host.resolve(rel, "")
        if path:
            run(path)
    # (the client runs every control of lua/vgui, not only those vgui_base.lua includes)
    done = {str(Path(p).resolve()).lower() for p in host.src}
    for f in sorted((GAME / "lua" / "vgui").glob("*.lua")):
        if str(f.resolve()).lower() not in done:
            run(str(f))
    L.execute(BOOT_AFTER_GMOD)
    run(str(AIS / "lua" / "autorun" / "advinv_loader.lua"))
    for d in sorted((GAME / "addons").glob("advinv-ext-*")):
        for f in sorted((d / "lua" / "autorun").glob("*.lua")):
            run(str(f))
    # scripted entities and weapons, as the client registers them: the base gamemode's, then AIS's
    base = GAME / "gamemodes" / "base" / "entities"
    for kind, glob_, table_, reg in (("entities", "ENT", "{ Type = 'anim' }", "scripted_ents.Register"),
                                     ("weapons", "SWEP", "{ Primary = {}, Secondary = {} }", "weapons.Register")):
        for root in (base / kind, AIS / "lua" / kind):
            if not root.is_dir():
                continue
            for item in sorted(root.iterdir()):
                if item.is_dir():
                    name = item.name
                    f = item / "cl_init.lua" if (item / "cl_init.lua").exists() else item / "shared.lua"
                    if not f.exists():
                        continue
                elif item.suffix == ".lua":
                    name, f = item.stem, item
                else:
                    continue
                L.execute(f"{glob_} = {table_} {glob_}.Folder = '{kind}/{name}' {glob_}.ClassName = '{name}'")
                run(str(f))
                L.execute(f"if {glob_} then {reg}({glob_}, '{name}') end {glob_} = nil")
    L.execute("hook.Run('Initialize') hook.Run('InitPostEntity') hook.Run('PostGamemodeLoaded')")
    L.execute(SERVER_IDS)


# (the numbers the server gives the items registered by name only, AdvInv.ServerIDs in sh_config.lua: the
# same classes in the same order, from DYNAMIC_ID_START; the client takes them as from advinv_ids)
SERVER_IDS = r"""
local init = AdvInv_InitItems or (hook.GetTable().InitPostEntity or {}).AdvInv_InitItems
if AdvInv and AdvInv.Items and init then
    local classes = table.GetKeys(AdvInv.Items)
    table.sort(classes)
    local ids, n = {}, 0
    for _, class in ipairs(classes) do
        if AdvInv.ClassID[class] == nil then
            ids[class] = AdvInv.DYNAMIC_ID_START + n
            n = n + 1
        end
    end
    AdvInv.ServerIDs = ids
    init()
end
"""


BOOT_AFTER_GMOD = r"""
GM = GM or { Name = "DarkRP" }
GAMEMODE = GAMEMODE or GM
if derma and derma.RefreshSkins then pcall(derma.RefreshSkins) end
"""


def frames(L, n, dt=0.1):
    g = L.globals()
    for _ in range(n):
        g.ENGINE_ADVANCE(dt)
        g.ENGINE_TIMERS()
        for name in ("Think", "Tick"):
            L.execute(f"pcall(hook.Run, '{name}')")
        g.ENGINE_THINK(g.ENGINE_ROOT)
        g.ENGINE_LAYOUT(g.ENGINE_ROOT)


def main(argv):
    import argparse
    import lupa.luajit21 as lj
    ap = argparse.ArgumentParser()
    ap.add_argument("scenario")
    ap.add_argument("out")
    ap.add_argument("--size", default="1920x1080")
    ap.add_argument("--bg")
    ap.add_argument("--frames", type=int, default=8)
    ap.add_argument("--crop", help="x,y,w,h of the screen to keep")
    ap.add_argument("--mount", help="more folders of models and materials (;-separated)")
    a = ap.parse_args(argv)
    w, h = (int(v) for v in a.size.split("x"))
    L = lj.LuaRuntime(unpack_returned_tuples=True)
    painter = Painter(w, h, a.bg)
    host = Host(L, painter)
    L.globals().HOST = host
    L.execute(f"SCREEN_W, SCREEN_H = {w}, {h}")
    boot(L, host)
    errs_boot = len(L.globals().ENGINE_ERRORS)
    L.globals().ENGINE_RUN(str(Path(a.scenario).resolve()))
    frames(L, a.frames)
    # a first paint without meshes: what the game's earlier frames did (the preview's camera is fitted
    # in LayoutEntity, before it draws, around the gear placed by the frame before)
    painter.dry = True
    L.globals().ENGINE_PAINT()
    painter.dry = False
    frames(L, 1)
    painter.img = painter.bg.copy()
    L.globals().ENGINE_PAINT()
    img = painter.img
    if a.crop:
        x, y, cw, ch = (int(v) for v in a.crop.split(","))
        img = img.crop((x, y, x + cw, y + ch))
    img.convert("RGB").save(a.out)
    errs = L.globals().ENGINE_ERRORS
    print(f"-> {a.out}  ({len(errs)} Lua errors, {errs_boot} while booting)")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
