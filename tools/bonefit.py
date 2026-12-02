"""A playermodel's gear worn on other playermodels, bent with them: bonemerged, each bone it is skinned to
corrected for the wearer's body (dev tool, not in the .gma; modelgear_pack.py item option "bend").

Bonemerged as it is, gear made for one skeleton sits wrong on another: the source's bones run elsewhere
inside its body (the Fallout 4 marine's spine 2.4 units further forward, his thighs twisted by 11
degrees) and its body is thinner or thicker. Each bone's correction is a bone-space affine matrix C: the
game draws the bone at M * C (cl_gear.lua, BuildBonePositions), and every bone without one is moved as
its nearest corrected ancestor is moved (a hand as its forearm, a clavicle as the spine), so the mesh
doesn't tear between them. Both bodies are measured in their bind pose, each body point taken by its
nearest bone segment (helper bones skin much of a citizen's arm); the gear's points by the bone they are
skinned to.

- Limbs (upper arms, forearms, thighs, calves, feet): x along the bone, scaled by the segment's length
  ratio; across it (y, z), each side of the piece moves by how much further (or less) the wearer's limb
  sticks out than the source's on that side.
- Spine (pelvis, spine bones): the band of torso heights the bone's gear covers (from the pelvis to the
  neck, as a fraction, so a taller torso has a taller band), with the neck and the head in it (a collar
  stands around them). Its height range maps onto the wearer's band; front to back, each side stands off
  the wearer's body as it stood off the source's (fitted in the band's lower and upper halves, the shift
  blended with the height between them: Spine2 runs from the chest to the back of the head, and the
  marine's chest and his neck are not offset alike from it); side to side centred, and widened as much as
  the wearer's torso is wider than the source's at the belly and the chest (one factor for every spine
  bone: the width of a band next to the arms or the hips is unreliable; widened only, never narrowed).

    python bonefit.py <source model> '<body bodygroups json>' '<gear bodygroups json>' <target model>

Stored per playermodel as 15 bones x 12 numbers (the matrix's 3x4 part), one byte each, base64
(AdvInv.BoneFit decodes it).
"""
import base64
import json
import sys
from pathlib import Path

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parent))
import mdl_render as mr  # noqa: E402
import refbody  # noqa: E402

V = "ValveBiped.Bip01_"
LIMB_BONES = ["L_UpperArm", "R_UpperArm", "L_Forearm", "R_Forearm", "L_Thigh", "R_Thigh", "L_Calf", "R_Calf",
              "L_Foot", "R_Foot"]
TORSO_BONES = ["Pelvis", "Spine", "Spine1", "Spine2", "Spine4"]
BONES = LIMB_BONES + TORSO_BONES  # the order they are stored in (sh_modelgear_items.lua: I.BONE_FIT_BONES)
CHILD = {"L_UpperArm": "L_Forearm", "R_UpperArm": "R_Forearm", "L_Forearm": "L_Hand", "R_Forearm": "R_Hand",
         "L_Thigh": "L_Calf", "R_Thigh": "R_Calf", "L_Calf": "L_Foot", "R_Calf": "R_Foot", "L_Foot": "L_Toe0",
         "R_Foot": "R_Toe0"}
# the other segments body points are measured by (each point to its nearest segment)
CONTEXT = [("Pelvis", "Spine"), ("Spine", "Spine1"), ("Spine1", "Spine2"), ("Spine2", "Spine4"), ("Spine4", "Neck1"),
           ("L_Clavicle", "L_UpperArm"), ("R_Clavicle", "R_UpperArm"), ("Neck1", "Head1")]
SCALE = (0.75, float(__import__("os").environ.get("BONEFIT_SCALE_MAX", "1.8")))  # a limb piece's side grows or shrinks no further (2.2 flung a bulky body's guard flaps off)
# a limb piece stands this much further off the wearer's limb than off its own soldier's, each side (a
# joint bent, a knee crouched, bulges the limb past what the piece covered: jeans through a knee plate)
LIMB_CLEAR = float(__import__("os").environ.get("BONEFIT_LIMB_CLEAR", "0.25"))
LIMB_GROW_MAX = float(__import__("os").environ.get("BONEFIT_LIMB_GROW_MAX", "2.5"))
# besides the whole segment, the band at the bent joint (T 0 at the bone's own joint, 1 at the next): the
# knee and the elbow, where a body thicker than the source's there, or bulging when bent, came through the
# piece (the middle of the segment averaged it away). Only there: the widest of every band, with their few
# points each, grew a citizen's arm guards 1.6 to 2.2 times for an arm the marine's size
JOINT_BAND = {"L_Thigh": (0.8, 1.0), "R_Thigh": (0.8, 1.0), "L_Calf": (0.0, 0.2), "R_Calf": (0.0, 0.2),
              "L_UpperArm": (0.8, 1.0), "R_UpperArm": (0.8, 1.0), "L_Forearm": (0.0, 0.2), "R_Forearm": (0.0, 0.2)}
LIMB_BAND_POINTS = 30
# bent poses measured too: a joint bent deforms the limb's mesh near it (a crouched knee bulges forward)
# differently on each body, which the bind pose doesn't show
LIMB_POSES = ("cidle_all",)  # (crouched: the knees bent the most; a rifle pose (elbows) tried: worse, the elbow's points measured in the wrong bone)
LENGTH = (0.8, 1.3)
CROSS = (0.6, float(__import__("os").environ.get("BONEFIT_CROSS_MAX", "2.2")))  # a spine band's depth (a Combine soldier's armoured chest: twice the marine's)
HEIGHT = (0.8, 1.25)  # a spine band's height
# side to side, the torso pieces grow as the wearer's torso is wider than the source's in these bands (a
# padded jacket, a big belly: the marine's plate covered the middle of it, the body round it and over the
# back shell's edges); never narrower (a slimmer body keeps the marine's plate, as it passed before)
WIDTH = (1.0, float(__import__("os").environ.get("BONEFIT_WIDTH_MAX", "1.5")))
WIDTH_BANDS = ("Spine", "Spine1")
SHEAR = 0.5  # (units of shift per unit of height, at most)
HEAD_BAND = 0.95  # a spine band reaching that high (the neck: 1) is anchored on the head at its top
SHIFT = 12.5  # units, either way (the code holds 12.7)


def points(model, sel):
    """The model's vertices in its bind pose, these bodygroups drawn (None: as it is), and the bone each
    is skinned to the most."""
    key = model[:-4].lower() + ".mdl"
    old = mr.BODYGROUPS.get(key)
    if sel is not None:
        mr.BODYGROUPS[key] = sel
    try:
        return refbody.skinned_vertices(model)
    finally:
        if sel is not None:
            if old is None:
                mr.BODYGROUPS.pop(key, None)
            else:
                mr.BODYGROUPS[key] = old


SURFACE_STEP = 1.0  # bodies measured on points over their triangles this far apart, not their vertices only
# (a low-poly armoured body, the Combine soldier, has a dozen vertices on its chest: its front was missed)


class Surface:
    """Points over a body's triangles: its vertices (points()'s, in that order), then samples inside each
    triangle as fixed blends of three vertices, so the same samples follow any posing of those vertices."""

    def __init__(self, model, sel):
        key = model[:-4].lower() + ".mdl"
        old = mr.BODYGROUPS.get(key)
        if sel is not None:
            mr.BODYGROUPS[key] = sel
        try:
            pos, _nrm, _uv, tris, _mats = mr.load_model(model, textures=False)
        finally:
            if sel is not None:
                if old is None:
                    mr.BODYGROUPS.pop(key, None)
                else:
                    mr.BODYGROUPS[key] = old
        used = sorted({t[k] for t in tris for k in range(3)})
        at = {v: n for n, v in enumerate(used)}
        idx, wts = [], []
        for t in tris:
            a, b, c = at[t[0]], at[t[1]], at[t[2]]
            pa, pb, pc = pos[t[0]], pos[t[1]], pos[t[2]]
            n = int(max(np.linalg.norm(pb - pa), np.linalg.norm(pc - pa), np.linalg.norm(pc - pb)) / SURFACE_STEP)
            if n < 2:
                continue
            for i in range(n + 1):
                for j in range(n + 1 - i):
                    if (i, j) in ((0, 0), (n, 0), (0, n)):
                        continue  # (the vertices themselves)
                    idx.append((a, b, c))
                    wts.append((1 - (i + j) / n, i / n, j / n))
        self.idx = np.array(idx, dtype=np.int64).reshape(-1, 3)
        self.w = np.array(wts).reshape(-1, 3)

    def __call__(self, P):
        if not len(self.idx):
            return P
        return np.vstack([P, (P[self.idx] * self.w[:, :, None]).sum(1)])


def posed_points(model, sel, sequence):
    """points(model, sel)'s vertices (the same ones, in the same order) posed by the sequence's first frame,
    and the posed bones' world matrices by name; None without that sequence."""
    import anims  # noqa: E402  (tools)
    import mount_check  # noqa: E402
    key = model[:-4].lower() + ".mdl"
    old = mr.BODYGROUPS.get(key)
    if sel is not None:
        mr.BODYGROUPS[key] = sel
    try:
        pos, _nrm, _uv, tris, _mats = mr.load_model(model, textures=False)
    finally:
        if sel is not None:
            if old is None:
                mr.BODYGROUPS.pop(key, None)
            else:
                mr.BODYGROUPS[key] = old
    world = anims.pose(model, sequence, 0)
    if world is None:
        return None
    B = refbody.bones(model)
    K = np.array([world[k] @ np.linalg.inv(B[k]["world"]) for k in range(len(B))])
    bi, wt = mount_check.vertex_weights(model)
    h = np.c_[pos, np.ones(len(pos))]
    P = np.zeros((len(pos), 3))
    for j in range(bi.shape[1]):
        P += wt[:, j, None] * np.einsum("nij,nj->ni", K[bi[:, j]], h)[:, :3]
    used = sorted({t[k] for t in tris for k in range(3)})
    return P[used], {B[k]["name"]: world[k] for k in range(len(B))}


def segments(model):
    """[(bone name, bone world matrix, start, end)] of the model's skeleton (bind pose)."""
    B = refbody.bones(model)
    idx = {b["name"]: k for k, b in enumerate(B)}
    out = []
    for a, c in [(b, CHILD[b]) for b in LIMB_BONES] + CONTEXT:
        if V + a in idx and V + c in idx:
            W = B[idx[V + a]]["world"]
            out.append((V + a, W, W[:3, 3], B[idx[V + c]]["world"][:3, 3]))
    return out


def _assign(P, S):
    D = np.full((len(P), len(S)), np.inf)
    T = np.zeros((len(P), len(S)))
    for j, (_n, _W, pa, pc) in enumerate(S):
        u = pc - pa
        L2 = max(float(u @ u), 1e-9)
        t = (P - pa) @ u / L2
        D[:, j] = np.linalg.norm(P - (pa + np.clip(t, 0, 1)[:, None] * u), axis=1)
        T[:, j] = t
    return D.argmin(1), T


def _local(W, P):
    return (np.c_[P, np.ones(len(P))] @ np.linalg.inv(W).T)[:, :3]


def _heights(worlds, P):
    """0 at the pelvis, 1 at the neck."""
    zp, zn = worlds[V + "Pelvis"][2, 3], worlds[V + "Neck1"][2, 3]
    return (P[:, 2] - zp) / (zn - zp)


def _torso_length(worlds):
    return max(worlds[V + "Neck1"][2, 3] - worlds[V + "Pelvis"][2, 3], 1e-3)


def _up_at(W, worlds, up, h):
    """The bone-space up coordinate (axis up of bone matrix W) of the height h (0 pelvis, 1 neck), on the
    vertical through the bone."""
    z = worlds[V + "Pelvis"][2, 3] + h * _torso_length(worlds)
    return float(_local(W, np.array([[W[0, 3], W[1, 3], z]]))[0, up])


class Body:
    """A playermodel's body in its bind pose: points, their segment, their height."""

    def __init__(self, model, P):
        self.model = model
        self.P = P
        self.S = segments(model)
        self.near, self.T = _assign(P, self.S)
        self.W = {b["name"]: b["world"] for b in refbody.bones(model)}
        self.h = _heights(self.W, P) if V + "Pelvis" in self.W and V + "Neck1" in self.W else None
        trunk = set(TORSO_BONES) | {"Neck1"}
        ok = np.array([s[0][len(V):] in trunk for s in self.S])
        self.trunk = ok[self.near]  # (the torso, the neck and the head)


class Source:
    """The playermodel the gear comes from: its body without the gear, and the gear, measured once."""

    def __init__(self, model, body_sel, gear_sel):
        Pb, _db = points(model, body_sel)
        Pg, dg = points(model, gear_sel)
        # the gear alone: drawn with it, the body's own parts (the marine's wetsuit: no blank choice) are
        # there too, and their points pulled each side's median inwards
        body = {tuple(p) for p in np.round(Pb, 3)}
        keep = np.array([tuple(p) not in body for p in np.round(Pg, 3)], dtype=bool)
        self.surface = Surface(model, body_sel)
        self.body = Body(model, self.surface(Pb))
        self.Pg, self.dg = Pg[keep], dg[keep]
        self.posed = [(self.surface(q[0]), q[1]) for q in (posed_points(model, body_sel, seq) for seq in LIMB_POSES)
                      if q is not None and len(q[0]) == len(Pb)]
        self.names = [b["name"] for b in refbody.bones(model)]
        self.hg = _heights(self.body.W, self.Pg) if self.body.h is not None else None


def bone_boxes(model, body_sel, gear_sel):
    """{bone name: (mins, maxs)} of the gear's points in the space of the bone each is skinned to the most:
    placed by the bones as drawn, they frame bonemerged gear in any pose (its inventory icon)."""
    src = Source(model, body_sel, gear_sel)
    B = refbody.bones(model)
    out = {}
    for b in sorted({int(x) for x in src.dg}):
        P = src.Pg[src.dg == b]
        if len(P) >= 3:
            L = _local(B[b]["world"], P)
            out[B[b]["name"]] = (L.min(0), L.max(0))
    return out


def _limb(src, tgt, name):
    """The bone-space correction of one limb bone, or None."""
    n = V + name
    js = [j for j, s in enumerate(src.body.S) if s[0] == n]
    jt = [j for j, s in enumerate(tgt.S) if s[0] == n]
    if not js or not jt or n not in src.names:
        return None
    j, k = js[0], jt[0]
    _n, W, pa, pc = src.body.S[j]
    _n, Wt, pat, pct = tgt.S[k]
    mb = (src.body.near == j) & (src.body.T[:, j] > 0.12) & (src.body.T[:, j] < 0.88)
    mt = (tgt.near == k) & (tgt.T[:, k] > 0.12) & (tgt.T[:, k] < 0.88)
    mg = src.dg == src.names.index(n)  # (the gear this bone moves)
    if mb.sum() < 8 or mt.sum() < 8 or mg.sum() < 8:
        return None
    Lb, Lt, Lg = _local(W, src.body.P[mb]), _local(Wt, tgt.P[mt]), _local(W, src.Pg[mg])
    cs, ct = np.median(Lb[:, 1:], 0), np.median(Lt[:, 1:], 0)
    # the bands along the bone, both bodies' points (each about its own middle line, cs / ct)
    bands = []
    for lo, hi in ([JOINT_BAND[name]] if name in JOINT_BAND else []):
        bb = (src.body.near == j) & (src.body.T[:, j] >= lo) & (src.body.T[:, j] < hi)
        bt = (tgt.near == k) & (tgt.T[:, k] >= lo) & (tgt.T[:, k] < hi)
        if bb.sum() >= LIMB_BAND_POINTS and bt.sum() >= LIMB_BAND_POINTS:
            bands.append((_local(W, src.body.P[bb]), _local(Wt, tgt.P[bt])))
            # the same points with the joints bent, in the bent bone's frame
            for (Ps, Ws), (Pt, Wt2) in zip(getattr(src, "posed", []), getattr(tgt, "posed", [])):
                if n in Ws and n in Wt2:
                    bands.append((_local(Ws[n], Ps[bb]), _local(Wt2[n], Pt[bt])))
    C = np.eye(4)
    for ax in (0, 1):  # the bone's y and z
        # each side: the source body's surface there (where the piece's inside lies) goes to the wearer's, plus
        # the clearance. (The lever was the gear's median distance, inside the body surface on a plate hugging
        # the arm, its inner faces counted: a citizen's arm the marine's size grew its guard 1.6 times.)
        ext, grow = {}, {}
        for sign in (1.0, -1.0):
            eb = np.percentile(np.maximum((Lb[:, 1 + ax] - cs[ax]) * sign, 0), 95)
            et = np.percentile(np.maximum((Lt[:, 1 + ax] - ct[ax]) * sign, 0), 95)
            ext[sign] = float(eb)
            g = float(et - eb)
            for Bb, Bt in (bands if __import__("os").environ.get("BONEFIT_BANDS", "1") == "1" else []):
                g = max(g, float(np.percentile(np.maximum((Bt[:, 1 + ax] - ct[ax]) * sign, 0), 90)
                                 - np.percentile(np.maximum((Bb[:, 1 + ax] - cs[ax]) * sign, 0), 90)))
            # (a bulky body's limb, a jacket with gear strapped to it, asked for far more: the guard's flaps,
            # scaled about the bone, flew off as wings; the guard grows this far past the source's limb at most)
            grow[sign] = min(g, LIMB_GROW_MAX) + LIMB_CLEAR
        span = ext[1.0] + ext[-1.0]
        a = (span + grow[1.0] + grow[-1.0]) / span if span > 0.5 else 1.0
        a = float(np.clip(a, *SCALE))
        b = ext[1.0] + grow[1.0] - a * ext[1.0]
        C[1 + ax, 1 + ax] = a
        C[1 + ax, 3] = float(np.clip(ct[ax] + b - cs[ax] * a, -SHIFT, SHIFT))
    C[0, 0] = float(np.clip(np.linalg.norm(pct - pat) / max(np.linalg.norm(pc - pa), 1e-3), *LENGTH))
    return C


def _side_fit(Ls, Lt, Lg, ax, lateral):
    """One cross axis of a spine band: (scale, (Mp, Mm, gp, gm)) or None. Mp, Mm: the medians of the gear
    on each side; gp, gm: how much further the wearer's body sticks out than the source's there."""
    if len(Ls) < 8 or len(Lt) < 8 or len(Lg) < 16:
        return None
    Sp, Sm = np.percentile(Ls[:, ax], [97, 3])
    Tp, Tm = np.percentile(Lt[:, ax], [97, 3])
    c = (Sp + Sm) / 2
    plus, minus = Lg[:, ax][Lg[:, ax] > c], Lg[:, ax][Lg[:, ax] < c]
    Mp = float(np.median(plus)) if len(plus) >= 8 else Sp
    Mm = float(np.median(minus)) if len(minus) >= 8 else Sm
    gp, gm = Tp - Sp, Tm - Sm
    a = 1 + (gp - gm) / (Mp - Mm) if Mp - Mm > 1 else 1.0
    a = 1.0 if ax == lateral else float(np.clip(a, *CROSS))
    return a, (Mp, Mm, gp, gm)


def _band(src, tgt, name):
    """A spine bone's band: (n, Ws, Ls, Lt, Lg, hs, ht, hg, lo, hi, mid, sel) or None."""
    n = V + name
    if n not in src.names or n not in tgt.W or src.hg is None or tgt.h is None:
        return None
    sel = src.dg == src.names.index(n)
    if sel.sum() < 30:
        return None
    lo, hi = np.percentile(src.hg[sel], [5, 95])
    mid = (lo + hi) / 2
    bs = src.body.trunk & (src.body.h >= lo) & (src.body.h <= hi)
    bt = tgt.trunk & (tgt.h >= lo) & (tgt.h <= hi)
    if bs.sum() < 20 or bt.sum() < 20:
        return None
    Ws = src.body.W[n]
    Ls, Lt, Lg = _local(Ws, src.body.P[bs]), _local(tgt.W[n], tgt.P[bt]), _local(Ws, src.Pg[sel])
    return n, Ws, Ls, Lt, Lg, src.body.h[bs], tgt.h[bt], src.hg[sel], lo, hi, mid, sel


def _width(src, tgt):
    """How much wider (side to side) the torso pieces go on the wearer: his torso's width over the source's
    in the WIDTH_BANDS (trunk points, 3rd to 97th percentile), their median, within WIDTH."""
    r = []
    for name in WIDTH_BANDS:
        band = _band(src, tgt, name)
        if band is None:
            continue
        Ws, Ls, Lt = band[1], band[2], band[3]
        lateral = int(np.argmax(np.abs(Ws[0, :3])))
        ws = np.subtract(*np.percentile(Ls[:, lateral], [97, 3]))
        wt = np.subtract(*np.percentile(Lt[:, lateral], [97, 3]))
        if ws > 1:
            r.append(wt / ws)
    return float(np.clip(np.median(r), *WIDTH)) if r else 1.0


def _spine(src, tgt, name, lat=1.0):
    """The bone-space correction of one spine bone, or None (lat: the side-to-side scale, _width)."""
    band = _band(src, tgt, name)
    if band is None:
        return None
    n, Ws, Ls, Lt, Lg, hs, ht, hg, lo, hi, mid, sel = band
    up = int(np.argmax(np.abs(Ws[2, :3])))  # (the bone's axis closest to the model's vertical)
    lateral = int(np.argmax(np.abs(Ws[0, :3])))  # (the bind pose faces -y: its sides along x)
    C = np.eye(4)
    # its height: the band's middle onto the wearer's, scaled by the torsos' lengths (from the skeletons, not
    # from the points: a citizen's face, dense with vertices, lifted a band with the head in it 6 units)
    us, ut = _up_at(Ws, src.body.W, up, (lo + hi) / 2), _up_at(tgt.W[n], tgt.W, up, (lo + hi) / 2)
    au = float(np.clip(_torso_length(tgt.W) / _torso_length(src.body.W), *HEIGHT))
    if Ws[2, up] * tgt.W[n][2, up] < 0:  # (the two bones' up axes opposite: no mapping)
        au, us, ut = 1.0, 0.0, 0.0
    C[up, up], C[up, 3] = au, float(np.clip(ut - au * us, -SHIFT, SHIFT))
    for ax in range(3):
        if ax == up:
            continue
        whole = _side_fit(Ls, Lt, Lg, ax, lateral)
        if whole is None:
            continue
        halves = [_side_fit(Ls[(hs >= a) & (hs <= b)], Lt[(ht >= a) & (ht <= b)], Lg[(hg >= a) & (hg <= b)], ax, lateral)
                  for a, b in ((lo, mid), (mid, hi))]
        both = all(h is not None for h in halves)
        a = float(np.mean([h[0] for h in halves])) if both else whole[0]
        if ax == lateral:
            a = lat

        def shift(fit):
            Mp, Mm, gp, gm = fit[1]
            return float(np.clip(((Mp + gp - a * Mp) + (Mm + gm - a * Mm)) / 2, -SHIFT, SHIFT))
        head = ax != lateral and hi >= HEAD_BAND and V + "Head1" in src.body.W and V + "Head1" in tgt.W
        if head and halves[0] is not None:
            # a band up to the neck: its top keeps its place from the head (the shell's ring behind the
            # helmet: by the upper back it went 5 units forward, into the helmet)
            xl = float(np.median(Lg[(hg >= lo) & (hg <= mid)][:, up]))
            hs_ = _local(Ws, src.body.W[V + "Head1"][:3, 3][None])[0]
            ht_ = _local(tgt.W[n], tgt.W[V + "Head1"][:3, 3][None])[0]
            xh = float(hs_[up])
            bl, bh = shift(halves[0]), float(np.clip(ht_[ax] - a * hs_[ax], -SHIFT, SHIFT))
            c = float(np.clip((bh - bl) / max(xh - xl, 1.0), -SHEAR, SHEAR))
            b0 = bl - c * xl
        elif both:
            xl = float(np.median(Lg[(hg >= lo) & (hg <= mid)][:, up]))
            xh = float(np.median(Lg[(hg >= mid) & (hg <= hi)][:, up]))
            bl, bh = shift(halves[0]), shift(halves[1])
            c = float(np.clip((bh - bl) / max(xh - xl, 1.0), -SHEAR, SHEAR))
            b0 = bl - c * xl
        else:
            c, b0 = 0.0, shift(whole)
        C[ax, ax], C[ax, up], C[ax, 3] = a, c, float(np.clip(b0, -SHIFT, SHIFT))
    return C


def corrections(src, target):
    """{bone short name: 4x4 bone-space matrix} on target (the bones the gear is skinned to and both
    skeletons have)."""
    Pt = points(target, None)[0]
    surf = Surface(target, None)
    tgt = Body(target, surf(Pt))
    tgt.posed = [(surf(q[0]), q[1]) for q in (posed_points(target, None, seq) for seq in LIMB_POSES)
                 if q is not None and len(q[0]) == len(Pt)]
    out = {}
    lat = _width(src, tgt)
    for name in BONES:
        C = _limb(src, tgt, name) if name in CHILD else _spine(src, tgt, name, lat)
        if C is not None:
            out[name] = C
    return out


# ---------------------------------------------------------------- storage

# one byte per term, 128 the identity's: scales (the diagonal) 1/100 per step (up to 2.27: the slim
# marine's plates over a thick body need 2.2; at 1/250 they stopped at 1.51), shears 1/250, shifts 1/10
# (up to 12.7 units: a piece grown that much moves further to stay centred)
Q_DIAG, Q_OFF, Q_SHIFT = 100, 250, 10


def _q_lin(v, ident):
    step = Q_DIAG if ident else Q_OFF
    return int(round(min(max((v - ident) * step + 128, 0), 255)))


def _q_shift(v):
    return int(round(min(max(v * Q_SHIFT + 128, 0), 255)))


def encode(corr):
    """15 bones x the 3x4 part of their matrix (row by row: 3 linear terms then the shift), one byte each,
    base64 (240 characters)."""
    data = bytearray()
    for name in BONES:
        C = corr.get(name, np.eye(4))
        for i in range(3):
            data += bytes([_q_lin(C[i, j], 1.0 if i == j else 0.0) for j in range(3)] + [_q_shift(C[i, 3])])
    return base64.b64encode(bytes(data)).decode("ascii")


def decode(text):
    data = base64.b64decode(text)
    out = {}
    for k, name in enumerate(BONES):
        q = data[k * 12:k * 12 + 12]
        C = np.eye(4)
        for i in range(3):
            for j in range(3):
                C[i, j] = (1.0 if i == j else 0.0) + (q[i * 4 + j] - 128) / (Q_DIAG if i == j else Q_OFF)
            C[i, 3] = (q[i * 4 + 3] - 128) / Q_SHIFT
        if not np.allclose(C, np.eye(4)):
            out[name] = C
    return out


def deltas(bones, worlds, corr):
    """World-space move of each bone (list, in the skeleton's order: parents first): its own correction
    (W C W^-1), else its nearest corrected ancestor's, else none. bones: refbody.bones() of the gear's model;
    worlds: its bones' world matrices where it is drawn; corr: {short name: C}."""
    out = []
    for k, b in enumerate(bones):
        n = b["name"]
        if n.startswith(V) and n[len(V):] in corr:
            out.append(worlds[k] @ corr[n[len(V):]] @ np.linalg.inv(worlds[k]))
        elif b["parent"] >= 0:
            out.append(out[b["parent"]])
        else:
            out.append(np.eye(4))
    return out


if __name__ == "__main__":
    s = Source(sys.argv[1], {int(k): v for k, v in json.loads(sys.argv[2]).items()},
               {int(k): v for k, v in json.loads(sys.argv[3]).items()})
    c = corrections(s, sys.argv[4])
    for n in BONES:
        if n in c:
            print(f"{n:11} " + "  ".join(" ".join(f"{x:5.2f}" for x in c[n][i]) for i in range(3)))
    e = encode(c)
    print(e, len(e))
    d = decode(e)
    print("max round-trip error", max((float(np.abs(c[n] - d.get(n, np.eye(4))).max()) for n in c), default=0.0))
