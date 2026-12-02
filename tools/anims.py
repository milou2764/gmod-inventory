"""A model posed by any of its sequences, as the game poses it (dev tool, not in the .gma).

anim0.py gives the first frame of a model's own first sequence. A playermodel's animations (walk_all,
idle_all_01, the hold types' idles, crouching...) are in the models it includes ($includemodel:
models/m_anm.mdl, f_anm.mdl, humans/male_shared.mdl...), often in their .ani file (animation blocks) and
in sections. This reads them: the sequence found by name (or by activity) in the model or what it
includes, its first animation, any frame of it, applied by bone name onto the model's own skeleton
(rotations from the animation; positions from the animation where it moves the bone, the model's own
elsewhere: its proportions are kept).

    sequences(model) -> [(name, activity name)] in the game's order (the model's own, then included ones)
    pose(model, sequence, frame=0) -> [4x4 bone -> model matrices], or None if there is no such sequence
"""
import math
import struct
import sys
from pathlib import Path

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parent))
import mdl_render as mr  # noqa: E402
import anim0  # noqa: E402

RAWPOS, RAWROT, ANIMPOS, ANIMROT, DELTA, RAWROT2 = 0x01, 0x02, 0x04, 0x08, 0x10, 0x20
SEQ_SIZE, ANIMDESC_SIZE, BONE_SIZE = 212, 100, 216


def _vpk_read(path):
    """The game's own file (its VPKs), not an addon's copy of it."""
    mr.vpk_read("models/player/group01/male_07.mdl")  # (opens the VPKs' trees)
    key = path.lower().replace("\\", "/")
    for v, entries, start in mr._trees:
        if key in entries:
            return mr.vpk.read_file(str(v), entries, start, key)
    return None


class Mdl:
    def __init__(self, path, data=None):
        self.path = path
        self.own = data is not None  # (the game's own copy: its .ani from the game's VPKs too)
        self.d = data if data is not None else mr.vpk_read(path)
        if self.d is None:
            raise FileNotFoundError(path)
        self._ani = None

    def i(self, o):
        return struct.unpack_from("<i", self.d, o)[0]

    def bones(self):
        d, i = self.d, self.i
        out = []
        for k in range(i(156)):
            o = i(160) + k * BONE_SIZE
            out.append({"name": mr.cstr(d, o + i(o)), "parent": i(o + 4), "pos": list(struct.unpack_from("<3f", d, o + 32)),
                        "quat": struct.unpack_from("<4f", d, o + 44), "rot": struct.unpack_from("<3f", d, o + 60),
                        "posscale": struct.unpack_from("<3f", d, o + 72), "rotscale": struct.unpack_from("<3f", d, o + 84)})
        return out

    def includes(self):
        out = []
        for k in range(self.i(336)):
            o = self.i(340) + k * 8
            out.append(mr.cstr(self.d, o + self.i(o + 4)))
        return out

    def seqs(self):
        out = []
        for k in range(self.i(188)):
            o = self.i(192) + k * SEQ_SIZE
            out.append((mr.cstr(self.d, o + self.i(o + 4)), mr.cstr(self.d, o + self.i(o + 8)), o))
        return out

    def ani(self):
        if self._ani is None:
            name = mr.cstr(self.d, self.i(348)) if self.i(348) else ""
            self._ani = ((_vpk_read(name) if self.own else mr.vpk_read(name)) or b"") if name else b""
        return self._ani


_models = {}


def _mdl(path):
    key = path.lower().replace("\\", "/")
    if key not in _models:
        try:
            _models[key] = Mdl(key)
        except FileNotFoundError:
            _models[key] = None
    return _models[key]


def _chain(model):
    """The model, then what it includes (and what those include), each once. An included animation model
    an addon replaces (wiltOS's: a stub it fills from Lua at runtime) is followed by the game's own."""
    out, todo, seen = [], [model], set()
    while todo:
        m = todo.pop(0)
        k = m.lower().replace("\\", "/")
        if k in seen:
            continue
        seen.add(k)
        mm = _mdl(k)
        if mm is None:
            continue
        out.append(mm)
        todo += mm.includes()
        if k != model.lower().replace("\\", "/"):
            own = _vpk_read(k)
            if own is not None and own != mm.d:
                base = Mdl(k, own)
                out.append(base)
                todo += base.includes()
    return out


def sequences(model):
    out = []
    for mm in _chain(model):
        for name, act, _o in mm.seqs():
            out.append((name, act))
    return out


def find(model, name=None, activity=None):
    """(Mdl, seqdesc offset) of the first sequence with that name (case-insensitive) or activity."""
    for mm in _chain(model):
        for n, act, o in mm.seqs():
            if (name and n.lower() == name.lower()) or (activity and act.lower() == activity.lower()):
                return mm, o
    return None


def _value(d, p, frame):
    """mstudioanimvalue_t runs at p: the value at frame (ExtractAnimValue)."""
    k = frame
    while True:
        valid, total = d[p], d[p + 1]
        if total == 0:
            return 0
        if k < total:
            idx = min(k, valid - 1) if valid else 0
            return struct.unpack_from("<h", d, p + 2 + 2 * idx)[0] if valid else 0
        k -= total
        p += 2 + 2 * valid


def _decode(data, a, bones, frame):
    """{anim bone index: (pos or None, quat or None)} of the animation data at offset a, at frame."""
    out = {}
    while True:
        bone, flags, nxt = data[a], data[a + 1], struct.unpack_from("<h", data, a + 2)[0]
        if bone >= len(bones):
            break
        b = bones[bone]
        p = a + 4
        q = pos = None
        if flags & RAWROT:
            x, y, zw = struct.unpack_from("<HHH", data, p)
            qx, qy, qz = (x - 32768) / 32768.0, (y - 32768) / 32768.0, ((zw & 0x7FFF) - 16384) / 16384.0
            qw = math.sqrt(max(0.0, 1 - qx * qx - qy * qy - qz * qz)) * (-1 if zw & 0x8000 else 1)
            q = (qx, qy, qz, qw)
            p += 6
        if flags & RAWROT2:
            v = struct.unpack_from("<Q", data, p)[0]
            qx = ((v & 0x1FFFFF) - 1048576) / 1048576.5
            qy = (((v >> 21) & 0x1FFFFF) - 1048576) / 1048576.5
            qz = (((v >> 42) & 0x1FFFFF) - 1048576) / 1048576.5
            qw = math.sqrt(max(0.0, 1 - qx * qx - qy * qy - qz * qz)) * (-1 if v >> 63 else 1)
            q = (qx, qy, qz, qw)
            p += 8
        if flags & ANIMROT:
            offs = struct.unpack_from("<3h", data, p)
            ang = []
            for j in range(3):
                val = _value(data, p + offs[j], frame) if offs[j] else 0
                ang.append(val * b["rotscale"][j] + (0 if flags & DELTA else b["rot"][j]))
            q = anim0.euler_quat(ang)
            p += 6
        if flags & RAWPOS:
            pos = [anim0.half(h) for h in struct.unpack_from("<3H", data, p)]
            p += 6
        elif flags & ANIMPOS:
            offs = struct.unpack_from("<3h", data, p)
            pos = []
            for j in range(3):
                val = _value(data, p + offs[j], frame) if offs[j] else 0
                pos.append(val * b["posscale"][j] + (0 if flags & DELTA else b["pos"][j]))
        out[bone] = (pos, q)
        if not nxt:
            break
        a += nxt
    return out


def frames(model, sequence):
    hit = find(model, sequence)
    if not hit:
        return 0
    mm, o = hit
    idx = struct.unpack_from("<h", mm.d, o + mm.i(o + 60))[0]
    return mm.i(mm.i(184) + idx * ANIMDESC_SIZE + 16)


def pose(model, sequence=None, frame=0, activity=None):
    """Bone -> model matrices of model posed by the sequence (its first animation) at frame."""
    target = _mdl(model)
    hit = find(model, sequence, activity)
    if target is None or hit is None:
        return None
    mm, o = hit
    d, i = mm.d, mm.i
    idx = struct.unpack_from("<h", d, o + i(o + 60))[0]
    ad = i(184) + idx * ANIMDESC_SIZE
    nframes = max(1, i(ad + 16))
    frame = int(frame) % nframes
    block, index = i(ad + 52), i(ad + 56)
    secframes = i(ad + 84)
    if secframes and i(ad + 80):
        sec = frame // secframes
        so = ad + i(ad + 80) + sec * 8
        block, index = struct.unpack_from("<ii", d, so)
        frame -= sec * secframes
    if block == 0:
        data, a = d, ad + index
    else:
        data = mm.ani()
        if not data:
            return None
        a = struct.unpack_from("<i", d, i(356) + block * 8)[0] + index
    abones = mm.bones()
    values = _decode(data, a, abones, frame)
    tbones = target.bones()
    by_name = {b["name"]: k for k, b in enumerate(abones)}
    world = []
    for k, b in enumerate(tbones):
        pos, q = list(b["pos"]), b["quat"]
        ak = by_name.get(b["name"])
        if ak is not None:
            ab = abones[ak]
            apos, aq = values.get(ak, (None, None))
            q = aq if aq is not None else ab["quat"]
            if apos is not None:
                pos = apos
        m = np.eye(4)
        m[:3, :3] = anim0.quat_matrix(q)
        m[:3, 3] = pos
        if b["parent"] >= 0:
            m = world[b["parent"]] @ m
        world.append(m)
    return world


if __name__ == "__main__":
    m = sys.argv[1]
    if len(sys.argv) == 2:
        for name, act in sequences(m)[:400]:
            print(f"{name:40} {act}")
    else:
        w = pose(m, sys.argv[2], int(sys.argv[3]) if len(sys.argv) > 3 else 0)
        names = [b["name"] for b in _mdl(m).bones()]
        for n in ("ValveBiped.Bip01_Pelvis", "ValveBiped.Bip01_Head1", "ValveBiped.Bip01_R_Hand", "ValveBiped.Bip01_R_Foot"):
            if w is not None and n in names:
                print(n, np.round(w[names.index(n)][:3, 3], 2))
