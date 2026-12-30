"""Shapes for tools/weapons/build.py, made with Blender's Python module (pip install bpy).

Everything is measured in millimetres on the weapon: u runs forward from the back of the receiver, v up
from the middle of the bore, x to the right. finish() turns that into the game's metres, with the muzzle
along -Z and the bore at y = 0.018 (higher for pistols).
"""
import math, struct
import bpy, bmesh
import numpy as np
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree

# name: linear colour, roughness, how metallic, grain (0 metal, 1 wood, 2 plastic, 3 smooth, 4 cloth, 5 leather)
MATS = {
    "steel":   ((0.030, 0.031, 0.034), 0.46, 0.75, 0),
    "park":    ((0.040, 0.041, 0.042), 0.62, 0.55, 0),
    "alu":     ((0.034, 0.035, 0.037), 0.55, 0.45, 0),
    "blued":   ((0.026, 0.027, 0.030), 0.36, 0.78, 0),
    "bare":    ((0.330, 0.325, 0.310), 0.34, 0.95, 0),
    "dark":    ((0.008, 0.008, 0.009), 0.85, 0.0, 3),
    "poly":    ((0.020, 0.020, 0.021), 0.62, 0.0, 2),
    "rubber":  ((0.014, 0.014, 0.014), 0.90, 0.0, 2),
    "walnut":  ((0.082, 0.038, 0.017), 0.52, 0.0, 1),
    "laminate":((0.150, 0.048, 0.015), 0.42, 0.0, 1),
    "plum":    ((0.055, 0.020, 0.016), 0.48, 0.0, 2),
    "bakelite":((0.105, 0.030, 0.011), 0.36, 0.0, 2),
    "glove":   ((0.030, 0.021, 0.013), 0.62, 0.0, 5),
    "cloth":   ((1.0, 1.0, 1.0), 0.95, 0.0, 4), # painted in the colour of the side
    "olive":   ((0.060, 0.066, 0.032), 0.70, 0.0, 2),
    "brass":   ((0.420, 0.270, 0.085), 0.30, 0.95, 0),
    "copper":  ((0.330, 0.140, 0.060), 0.32, 0.95, 0),
    "glass":   ((0.020, 0.030, 0.055), 0.05, 0.0, 3),
    "white":   ((0.550, 0.550, 0.500), 0.60, 0.0, 3),
    "grey":    ((0.110, 0.120, 0.110), 0.60, 0.0, 3),
}
MAT_IDS = list(MATS)

def fillet(pts, closed=True):
    """Rounds the corners of [(u, v), (u, v, radius), ...]."""
    out, n = [], len(pts)
    for i, p in enumerate(pts):
        r = p[2] if len(p) > 2 else 0.0
        c = Vector(p[:2])
        if r <= 0 or (not closed and i in (0, n - 1)):
            out.append(c); continue
        a, b = Vector(pts[i - 1][:2]) - c, Vector(pts[(i + 1) % n][:2]) - c
        la, lb = a.length, b.length
        a, b = a / la, b / lb
        half = math.acos(max(-1, min(1, a.dot(b)))) / 2
        if half > math.radians(88):
            out.append(c); continue
        t = min(r / math.tan(half), la * 0.48, lb * 0.48)
        r = t * math.tan(half)
        mid = c + (a + b).normalized() * (r / math.sin(half))
        s, e = c + a * t - mid, c + b * t - mid
        sweep = s.angle_signed(e)
        k = max(2, int(math.degrees(abs(sweep)) / 11) + 1)
        for j in range(k + 1):
            w = -sweep * j / k
            out.append(mid + Vector((s.x * math.cos(w) - s.y * math.sin(w), s.x * math.sin(w) + s.y * math.cos(w))))
    return out

class Gun:
    def __init__(self, name, z0, y0=18.0):
        self.name, self.z0, self.y0, self.objs = name, z0 / 1000, y0 / 1000, []
        bpy.ops.wm.read_factory_settings(use_empty=True)

    # ---------------------------------------------------------------- making solids
    def _add(self, bm, mat, bevel, part, seg=2, angle=32):
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        me = bpy.data.meshes.new("m"); bm.to_mesh(me); bm.free()
        for f in me.polygons: f.use_smooth = True
        ob = bpy.data.objects.new("o", me); bpy.context.collection.objects.link(ob)
        ob["mat"], ob["bevel"], ob["part"], ob["seg"], ob["angle"] = mat, bevel, part, seg, angle
        self.objs.append(ob)
        return ob

    def side(self, pts, w, mat="steel", bevel=1.0, x=0.0, part="body", **kw):
        """A plate cut to an outline seen from the side, w thick."""
        o = fillet(pts); bm = bmesh.new()
        a = [bm.verts.new((x - w / 2, p.y, p.x)) for p in o]
        b = [bm.verts.new((x + w / 2, p.y, p.x)) for p in o]
        bm.faces.new(a); bm.faces.new(b[::-1])
        for i in range(len(o)):
            j = (i + 1) % len(o); bm.faces.new((a[i], b[i], b[j], a[j]))
        return self._add(bm, mat, bevel, part, **kw)

    def front(self, pts, u0, u1, mat="steel", bevel=1.0, part="body", **kw):
        """An outline [(x, v)] seen from the muzzle, drawn out from u0 to u1."""
        o = fillet(pts); bm = bmesh.new()
        a = [bm.verts.new((p.x, p.y, u0)) for p in o]
        b = [bm.verts.new((p.x, p.y, u1)) for p in o]
        bm.faces.new(a); bm.faces.new(b[::-1])
        for i in range(len(o)):
            j = (i + 1) % len(o); bm.faces.new((a[i], b[i], b[j], a[j]))
        return self._add(bm, mat, bevel, part, **kw)

    def top(self, pts, v0, v1, mat="steel", bevel=1.0, part="body", **kw):
        """An outline [(u, x)] seen from above."""
        o = fillet(pts); bm = bmesh.new()
        a = [bm.verts.new((p.y, v0, p.x)) for p in o]
        b = [bm.verts.new((p.y, v1, p.x)) for p in o]
        bm.faces.new(a); bm.faces.new(b[::-1])
        for i in range(len(o)):
            j = (i + 1) % len(o); bm.faces.new((a[i], b[i], b[j], a[j]))
        return self._add(bm, mat, bevel, part, **kw)

    def box(self, u0, u1, v0, v1, w, mat="steel", bevel=0.8, x=0.0, part="body", **kw):
        return self.side([(u0, v0), (u1, v0), (u1, v1), (u0, v1)], w, mat, bevel, x, part, **kw)

    def lathe(self, prof, mat="steel", bevel=0.5, v=0.0, x=0.0, part="body", n=28, tilt=0.0, **kw):
        """A turned part: [(u, radius), ...] round an axis along the bore."""
        bm = bmesh.new(); rings = []
        u0 = prof[0][0]
        for u, r in prof:
            du = u - u0
            c = (x, v + du * math.sin(tilt), u0 + du * math.cos(tilt))
            rings.append([bm.verts.new((c[0] + r * math.cos(k * math.tau / n), c[1] + r * math.sin(k * math.tau / n), c[2])) for k in range(n)])
        bm.faces.new(rings[0]); bm.faces.new(rings[-1][::-1])
        for a, b in zip(rings, rings[1:]):
            for k in range(n):
                j = (k + 1) % n; bm.faces.new((a[k], b[k], b[j], a[j]))
        return self._add(bm, mat, bevel, part, **kw)

    def rod(self, a, b, r, mat="steel", bevel=0.4, r2=None, part="body", n=16, **kw):
        """A straight round bar between two points (u, v, x)."""
        A, B = Vector((a[2], a[1], a[0])), Vector((b[2], b[1], b[0]))
        d = (B - A).normalized(); s = d.orthogonal().normalized(); t = d.cross(s)
        bm = bmesh.new(); rr = []
        for c, rad in ((A, r), (B, r if r2 is None else r2)):
            rr.append([bm.verts.new(c + s * rad * math.cos(k * math.tau / n) + t * rad * math.sin(k * math.tau / n)) for k in range(n)])
        bm.faces.new(rr[0]); bm.faces.new(rr[1][::-1])
        for k in range(n):
            j = (k + 1) % n; bm.faces.new((rr[0][k], rr[1][k], rr[1][j], rr[0][j]))
        return self._add(bm, mat, bevel, part, **kw)

    def pin(self, u, v, r, w, mat="steel", bevel=0.4, x=0.0, part="body", n=16):
        return self.rod((u, v, x - w / 2), (u, v, x + w / 2), r, mat, bevel, part=part, n=n)

    def ring(self, u, v, r0, r1, thick, mat="steel", bevel=0.4, x=0.0, part="body", n=24, axis="u"):
        """A washer round the bore line, or round x."""
        bm = bmesh.new(); L = []
        for d in (-thick / 2, thick / 2):
            for r in (r0, r1):
                q = []
                for k in range(n):
                    a = k * math.tau / n; c, s = r * math.cos(a), r * math.sin(a)
                    q.append(bm.verts.new((x + c, v + s, u + d) if axis == "u" else (x + d, v + s, u + c)))
                L.append(q)
        a0, a1, b0, b1 = L
        for k in range(n):
            j = (k + 1) % n
            for p, q in ((a0, a1), (a1, b1), (b1, b0), (b0, a0)):
                bm.faces.new((p[k], q[k], q[j], p[j]))
        ob = self._add(bm, mat, bevel, part)
        ob["ring"] = True # its flat sides stay in pieces: as one face, the hole can be filled in
        return ob

    def loft(self, secs, mat="walnut", bevel=0.0, part="body", n=28, x=0.0, **kw):
        """A shaped part: sections (u, top, bottom, half width, squareness) joined smoothly.
        A squareness of 2 is an ellipse, 4 and up a rounded box. An optional sixth value moves the widest
        point up or down, from -1 to 1."""
        s = [tuple(q) + ((0.0,) if len(q) == 5 else ()) for q in secs]
        fine = []
        for i in range(len(s) - 1):
            p0, p1, p2, p3 = s[max(0, i - 1)], s[i], s[i + 1], s[min(len(s) - 1, i + 2)]
            span = p2[0] - p1[0]; k = max(1, int(abs(span) / 9))
            for j in range(k):
                t = j / k; q = [p1[0] + span * t]
                for c in range(1, 6):
                    m1 = (p2[c] - p0[c]) / ((p2[0] - p0[0]) or 1) * span if i > 0 else (p2[c] - p1[c])
                    m2 = (p3[c] - p1[c]) / ((p3[0] - p1[0]) or 1) * span if i < len(s) - 2 else (p2[c] - p1[c])
                    # no overshoot
                    d = p2[c] - p1[c]
                    m1 = 0 if d * m1 <= 0 else math.copysign(min(abs(m1), 3 * abs(d)), d)
                    m2 = 0 if d * m2 <= 0 else math.copysign(min(abs(m2), 3 * abs(d)), d)
                    q.append((2*t**3-3*t**2+1)*p1[c] + (t**3-2*t**2+t)*m1 + (3*t**2-2*t**3)*p2[c] + (t**3-t**2)*m2)
                fine.append(q)
        fine.append(list(s[-1]))
        bm = bmesh.new(); rings = []
        for u, top, bot, hw, ex, up in fine:
            r = []
            for k in range(n):
                a = (k + 0.5) * math.tau / n; c, q = math.cos(a), math.sin(a)
                e = 2.0 / ex
                px = math.copysign(abs(c) ** e, c); py = math.copysign(abs(q) ** e, q)
                wide = 1.0 - 0.32 * abs(up) * (1 - up * py) / 1.0 if up else 1.0
                r.append(bm.verts.new((x + px * hw * wide, (top + bot) / 2 + py * (top - bot) / 2, u)))
            rings.append(r)
        bm.faces.new(rings[0]); bm.faces.new(rings[-1][::-1])
        for a, b in zip(rings, rings[1:]):
            for k in range(n):
                j = (k + 1) % n; bm.faces.new((a[k], b[k], b[j], a[j]))
        return self._add(bm, mat, bevel, part, **kw)

    def strip(self, path, w, t, mat="steel", bevel=0.4, x=0.0, part="body", **kw):
        """A bent strap seen from the side, like a trigger guard: open path, w wide across, t thick."""
        p = fillet(path, closed=False); up, dn = [], []
        for i, c in enumerate(p):
            d = (p[min(i + 1, len(p) - 1)] - p[max(i - 1, 0)]).normalized()
            m = Vector((-d.y, d.x)) * t / 2
            up.append(c + m); dn.append(c - m)
        return self.side([tuple(q) for q in up + dn[::-1]], w, mat, bevel, x, part, **kw)

    def wire(self, path, r, mat="steel", part="body", n=10):
        """A bent round wire through points (u, v, x)."""
        P = [Vector((q[2], q[1], q[0])) for q in path]; bm = bmesh.new(); rings = []; s = None
        for i, c in enumerate(P):
            d = (P[min(i + 1, len(P) - 1)] - P[max(i - 1, 0)]).normalized()
            s = d.orthogonal().normalized() if s is None else (s - d * s.dot(d)).normalized()
            t = d.cross(s)
            rings.append([bm.verts.new(c + s * r * math.cos(k * math.tau / n) + t * r * math.sin(k * math.tau / n)) for k in range(n)])
        bm.faces.new(rings[0]); bm.faces.new(rings[-1][::-1])
        for a, b in zip(rings, rings[1:]):
            for k in range(n):
                j = (k + 1) % n; bm.faces.new((a[k], b[k], b[j], a[j]))
        return self._add(bm, mat, 0.0, part)

    def flesh(self, chains, mat, part, voxel=1.5, smooth=5, tris=5000, fold=0.0):
        """Hands and sleeves: chains of balls [(u, v, x, radius), ...] melted into one skin."""
        bm = bmesh.new()
        for chain in chains:
            run = 0.0
            for (a, b) in zip(chain, chain[1:]):
                d = math.dist(a[:3], b[:3]); k = max(1, int(d / (min(a[3], b[3]) * 0.22)))
                for i in range(k + 1):
                    t = i / k; p = [x + (y - x) * t for x, y in zip(a, b)]; s = run + d * t
                    r = p[3] * (1 + fold * (math.sin(s * 0.21) * 0.6 + math.sin(s * 0.47 + 1.3) * 0.4))
                    m = Matrix.Translation((p[2], p[1], p[0]))
                    bmesh.ops.create_icosphere(bm, subdivisions=2 if r < 20 else 3, radius=r, matrix=m)
                run += d
        ob = self._add(bm, mat, 0.0, part)
        m = ob.modifiers.new("r", "REMESH"); m.mode = "VOXEL"; m.voxel_size = voxel; self._apply(ob)
        m = ob.modifiers.new("s", "SMOOTH"); m.factor = 0.5; m.iterations = smooth; self._apply(ob)
        have = sum(len(p.vertices) - 2 for p in ob.data.polygons)
        if have > tris:
            m = ob.modifiers.new("d", "DECIMATE"); m.ratio = tris / have; self._apply(ob)
        return ob

    # ---------------------------------------------------------------- changing them
    def both(self, make):
        """Calls make(+1) and make(-1), for things on either side."""
        return [make(1), make(-1)]

    def cut(self, ob, *cutters, join=False):
        for c in cutters:
            m = ob.modifiers.new("b", "BOOLEAN"); m.object = c
            m.operation = "UNION" if join else "DIFFERENCE"; m.solver = "EXACT"
            self._apply(ob); self.objs.remove(c); bpy.data.objects.remove(c)
        return ob

    def turn(self, obs, deg, u, v, axis="x"):
        """Turns parts about a point: "x" tips the front up, "u" rolls, "v" swings to the side."""
        a = math.radians(deg); c, s = math.cos(a), math.sin(a)
        for ob in (obs if isinstance(obs, list) else [obs]):
            for q in ob.data.vertices:
                x, y, z = q.co.x, q.co.y - v, q.co.z - u
                if axis == "x": y, z = y * c + z * s, z * c - y * s
                elif axis == "u": x, y = x * c - y * s, x * s + y * c
                else: x, z = x * c + z * s, z * c - x * s
                q.co = (x, y + v, z + u)
        return obs

    def _apply(self, ob):
        dg = bpy.context.evaluated_depsgraph_get()
        me = bpy.data.meshes.new_from_object(ob.evaluated_get(dg))
        ob.modifiers.clear(); old = ob.data; ob.data = me; bpy.data.meshes.remove(old)

    # ---------------------------------------------------------------- output
    def finish(self, path, longest=11.0):
        chunks = []
        for ob in self.objs:
            bm = bmesh.new(); bm.from_mesh(ob.data)
            bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=0.004)
            bmesh.ops.dissolve_degenerate(bm, edges=bm.edges, dist=0.004)
            if not ob.get("ring"): bmesh.ops.dissolve_limit(bm, angle_limit=0.002, verts=bm.verts, edges=bm.edges)
            bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
            bm.to_mesh(ob.data); bm.free()
            for f in ob.data.polygons: f.use_smooth = True
            if ob["bevel"] > 0:
                m = ob.modifiers.new("v", "BEVEL")
                m.width, m.segments, m.limit_method, m.angle_limit = ob["bevel"], ob["seg"], "ANGLE", math.radians(ob["angle"])
                m.harden_normals = True; m.use_clamp_overlap = True; m.miter_outer = "MITER_ARC"
                self._apply(ob)
            bm = bmesh.new(); bm.from_mesh(ob.data)
            for _ in range(6): # long faces need points between their ends to carry the shading
                long = [e for e in bm.edges if e.calc_length() > longest]
                if not long or ob["bevel"] < 0.3 and len(bm.faces) > 4000: break
                bmesh.ops.subdivide_edges(bm, edges=long, cuts=1, use_grid_fill=False)
                longest_now = max(e.calc_length() for e in bm.edges)
                if longest_now <= longest: break
            bmesh.ops.triangulate(bm, faces=bm.faces, quad_method="BEAUTY", ngon_method="BEAUTY")
            bm.to_mesh(ob.data); bm.free()
            chunks.append(ob)
        # shading: how much sky each point sees, and which edges the finish has worn off
        V, F = [], []
        for ob in chunks:
            o = len(V); V += [v.co.copy() for v in ob.data.vertices]
            F += [tuple(o + i for i in p.vertices) for p in ob.data.polygons]
        tree = BVHTree.FromPolygons(V, F, all_triangles=True)
        g = (1 + 5 ** 0.5) / 2; R = 56
        rays = [Vector((math.cos(math.tau * i / g) * math.sqrt(1 - z * z), math.sin(math.tau * i / g) * math.sqrt(1 - z * z), z)) for i in range(R) for z in [1 - (2 * i + 1) / R]]
        rows, tris = [], {}
        parts = sorted({o["part"] for o in chunks})
        for ob in chunks:
            me = ob.data; bm = bmesh.new(); bm.from_mesh(me)
            shade, worn = [], []
            for v in bm.verts:
                nrm = v.normal; hit = tot = 0.0; at = v.co + nrm * 0.25
                for r in rays:
                    d = r.dot(nrm)
                    if d < 0.08: continue
                    tot += d; h = tree.ray_cast(at, r, 45.0)
                    if h[0] is not None: hit += d * (1.0 - h[3] / 45.0) ** 0.7
                shade.append(1.0 - hit / max(tot, 1e-6))
                bend = [e.calc_face_angle_signed(0.0) / max(0.35, min(3.0, e.calc_length())) * min(3.0, e.calc_length()) for e in v.link_edges if len(e.link_faces) == 2]
                worn.append(max(0.0, min(1.0, max(bend or [0.0]) / 0.7)))
            bm.free()
            nn = me.corner_normals; col, rough, metal, grain = MATS[ob["mat"]]
            out = tris.setdefault(ob["part"], [])
            for p in me.polygons:
                q = list(p.loop_indices); vs = list(p.vertices)
                for k in (0, 1, 2): # forward becomes -Z, which also turns the faces round for Godot
                    c, n_, i = me.vertices[vs[k]].co, nn[q[k]].vector, vs[k]
                    out.append((c.x / 1000, self.y0 + c.y / 1000, self.z0 - c.z / 1000, n_.x, n_.y, -n_.z, *col, rough, metal, grain, shade[i], worn[i]))
        with open(path, "wb") as f:
            f.write(struct.pack("<I", len(tris)))
            for name, rowsp in tris.items():
                A = np.array(rowsp, dtype=np.float32)
                # share equal corners
                key = np.round(A * np.array([2e5] * 3 + [500] * 3 + [1e4] * 8, dtype=np.float64)).astype(np.int64)
                _, first, inv = np.unique(key, axis=0, return_index=True, return_inverse=True)
                b = name.encode(); f.write(struct.pack("<I", len(b)) + b + struct.pack("<II", len(first), len(inv)))
                f.write(A[first].astype("<f4").tobytes()); f.write(inv.reshape(-1).astype("<i4").tobytes())
                print("  %-10s %6d triangles %6d points" % (name, len(rowsp) // 3, len(first)))
