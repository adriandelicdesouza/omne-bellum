"""Builds every small arm of the game from measurements: python build.py OUT_DIR [name ...]

The shapes follow well-known weapons of the 1980s from general knowledge of their lengths and layout.
They carry no maker's marks and use no downloaded model. tools/weapons/pack.gd turns the result into
assets/weapons/*.res.
"""
import sys, os, math
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from kit import Gun

# ------------------------------------------------------------------ parts that several weapons share

def trigger(g, u, v, mat="steel", drop=24, part="trigger"):
    g.side([(u - 5, v + 6), (u + 6, v + 6), (u + 5, v - 4, 6), (u + 7, v - drop + 5, 8), (u + 11, v - drop, 1.5), (u + 7, v - drop - 1.5, 1.5), (u + 1, v - drop + 5, 9), (u - 2, v - 5, 5)], 7, mat, 1.6, part=part, seg=3)

def screw(g, u, v, x, r=3.5, mat="steel", part="body"):
    s = 1 if x > 0 else -1
    g.cut(g.rod((u, v, x - s), (u, v, x + s * 1.1), r, mat, 0.35, part=part), g.box(u - r * 1.2, u + r * 1.2, v - 0.5, v + 0.5, 1.6, x=x + s * 1.1, bevel=0))

def swivel(g, u, v, w=26, drop=16, mat="steel"):
    g.box(u - 5, u + 5, v - 1, v + 5, 12, mat, 1.0)
    h = w / 2
    g.wire([(u, v, -5), (u, v - 2, -h + 2), (u, v - 5, -h), (u, v - drop + 3, -h), (u, v - drop, -h + 3), (u, v - drop, h - 3), (u, v - drop + 3, h), (u, v - 5, h), (u, v - 2, h - 2), (u, v, 5)], 1.6, mat)

def cartridge(g, u, v, x, case=45, r=4.8, tip=19, part="body", tilt=None):
    g.lathe([(u - case * 0.5, r), (u - case * 0.5 + 1.4, r), (u - case * 0.5 + 1.6, r * 0.86), (u - case * 0.5 + 3, r * 0.86), (u - case * 0.5 + 3.4, r), (u + case * 0.25, r * 0.95), (u + case * 0.36, r * 0.66), (u + case * 0.5, r * 0.66)], "brass", 0.0, v, x, part, n=12)
    g.lathe([(u + case * 0.5 - 1, r * 0.58), (u + case * 0.5 + tip * 0.35, r * 0.57), (u + case * 0.5 + tip * 0.7, r * 0.36), (u + case * 0.5 + tip, r * 0.08)], "copper", 0.0, v, x, part, n=12)

def bipod(g, u, v, long, splay=17, mat="steel", foot="flat", r=6.0, sweep=4):
    """Legs hanging open. The game folds the part forward or back about (u, v)."""
    g.pin(u, v, 5, 26, mat, 0.6, part="bipod")
    for s in (1, -1):
        dx = math.tan(math.radians(splay)) * long
        a, b = (u, v - 4, s * 10), (u + sweep, v - long, s * (10 + dx))
        mid = tuple(p + (q - p) * 0.52 for p, q in zip(a, b))
        g.rod(a, mid, r, mat, 0.5, part="bipod")
        g.rod(tuple(p + (q - p) * 0.49 for p, q in zip(a, b)), tuple(p + (q - p) * 0.53 for p, q in zip(a, b)), r * 1.22, mat, 0.6, part="bipod")
        g.rod(mid, b, r * 0.74, mat, 0.4, part="bipod")
        if foot == "flat":
            f = g.top([(b[0] - 17, b[2] - 11, 5), (b[0] + 17, b[2] - 11, 5), (b[0] + 17, b[2] + 11, 5), (b[0] - 17, b[2] + 11, 5)], b[1] - 5, b[1] - 1, mat, 0.8, part="bipod")
        else:
            g.rod((b[0] - 3, b[1] + 6, b[2]), (b[0] + 2, b[1] - 6, b[2] + s * 2), r * 1.15, mat, 1.0, part="bipod")

def scope(g, u, v, long, eye_r, tube_r, bell_r, eye_len=52, bell_len=52, mat="park", turrets=0.47):
    """A telescope. The glass at the eye is drawn by the game, so that end stays hollow."""
    t = eye_len * 0.55
    body = g.lathe([(u - 4, eye_r + 3.4), (u + t, eye_r + 3.4), (u + eye_len, tube_r), (u + long - bell_len, tube_r), (u + long - bell_len * 0.45, bell_r), (u + long, bell_r)], mat, 0.9, v, n=40)
    g.cut(body, g.lathe([(u - 6, eye_r + 1.2), (u + 7, eye_r)], "dark", 0, v, n=40), g.lathe([(u + long - 14, bell_r - 2.4), (u + long + 3, bell_r - 1.6)], "dark", 0, v, n=40))
    g.lathe([(u + 5, eye_r + 0.8), (u + 8, eye_r + 0.8)], "dark", 0, v, n=32)
    g.lathe([(u + long - 13, bell_r - 2.0), (u + long - 11, bell_r - 2.0)], "glass", 0, v, n=32)
    for k in range(18): # grip on the focusing ring
        a = k * math.tau / 18
        g.rod((u + 6, v + math.sin(a) * (eye_r + 3.2), math.cos(a) * (eye_r + 3.2)), (u + t - 6, v + math.sin(a) * (eye_r + 3.2), math.cos(a) * (eye_r + 3.2)), 0.9, mat, 0, n=6)
    m = u + long * turrets
    for a, b in (((m, v, 0), (m, v + tube_r + 17, 0)), ((m, v, 0), (m, v, tube_r + 17))):
        g.rod(a, b, 9.0, mat, 0.8, n=24)
        d = tuple((q - p) / math.dist(a, b) for p, q in zip(a, b))
        end = math.dist(a, b)
        p = lambda k: tuple(s + e * k for s, e in zip(a, d))
        g.rod(p(end - 8), p(end + 2), 11.0, mat, 1.0, n=24)
        g.rod(p(end - 9.2), p(end - 8.4), 11.2, "white", 0.1, n=24)
    return m

def bullet_hole(g, ob, u, r, v=0.0, deep=25):
    return g.cut(ob, g.lathe([(u - deep, r), (u + 5, r)], "dark", 0, v, n=20))

# ------------------------------------------------------------------ the 5.56 mm rifle of the west

def assault_rifle():
    g = Gun("assault_rifle", 200)
    # Lower receiver
    low = g.side([(0, -13), (0, -40, 5), (14, -46, 6), (92, -46, 3), (98, -80, 2), (166, -72, 2), (170, -40, 8), (182, -33, 5), (182, -13)], 24, "alu", 1.4)
    well = g.side([(97, -30, 4), (97, -81, 2), (167, -73, 2), (171, -30, 5)], 31, "alu", 2.0)
    g.cut(well, g.side([(103, -60), (102, -95), (163, -90), (164, -60)], 24.5, bevel=0))
    g.box(4, 96, -40, -15, 28, "alu", 2.2)
    g.pin(12, -22, 8, 29, "alu", 1.0)
    for u, v in ((60, -31), (86, -31), (176, -22), (10, -24)):
        g.pin(u, v, 3.0, 30.4, "steel", 0.5)
    g.pin(60, -23, 7, 29.6, "alu", 0.8)
    for s in (1, -1): # selector, magazine release, bolt catch
        if s < 0:
            g.pin(60, -23, 5.5, 4, "steel", 0.7, x=-16)
            g.turn(g.box(58, 84, -26, -20, 4.0, "steel", 1.2, x=-18), 8, 60, -23)
            g.side([(100, -14, 2), (112, -14, 2), (112, -30, 3), (106, -40, 2), (100, -40, 2)], 3.5, "steel", 0.9, x=-16.8)
        else:
            g.pin(92, -36, 4.8, 5, "steel", 0.7, x=16.5)
            g.side([(84, -26, 3), (100, -26, 3), (100, -30), (98, -45, 3), (86, -45, 3)], 3, "alu", 0.8, x=15)
    # Upper receiver and carrying handle
    up = g.front([(-13, -13), (13, -13), (14.5, -4, 3), (15, 8, 8), (9, 19, 6), (-9, 19, 6), (-15, 8, 8), (-14.5, -4, 3)], 0, 188, "alu", 1.0)
    g.cut(up, g.box(94, 158, -6, 12, 20, x=16, bevel=0), g.lathe([(80, 10.6), (175, 10.6)], n=24, bevel=0))
    g.box(93, 159, -12, -7, 3.0, "alu", 0.8, x=15.4)
    g.turn(g.side([(95, -8, 2), (157, -8, 2), (157, -25, 3), (95, -25, 3)], 1.8, "steel", 0.5, x=17.2), 0, 0, 0)
    g.rod((94, -7.5, 17), (158, -7.5, 17), 1.5, "steel", 0.2)
    g.side([(74, -8, 3), (90, -8, 2), (88, 13, 4), (78, 13, 5)], 12, "alu", 2.5, x=16) # throws the cases forward
    fa = g.rod((36, 2, 12), (20, 5, 25), 7.5, "alu", 1.0); g.rod((21, 4.8, 24), (14, 6.2, 30), 6.4, "steel", 1.0)
    handle = g.side([(6, 14), (4, 40, 6), (10, 73, 5), (46, 73, 2), (52, 66, 4), (150, 66, 4), (160, 73, 2), (170, 71, 4), (186, 28, 12), (186, 14)], 20, "alu", 1.6)
    g.cut(handle, g.side([(44, 22, 8), (38, 46, 8), (52, 54, 8), (140, 54, 10), (156, 24, 10)], 40, bevel=0), g.box(-10, 175, 58, 90, 12.5, bevel=0))
    # Sights: a ring at the back, a post between ears at the front
    g.ring(28, 66, 4.3, 6.6, 2.6, "steel", 0.4, n=28); g.box(26, 30, 56, 60.5, 6, "steel", 0.4)
    g.pin(28, 60, 8.2, 8, "steel", 0.8, x=15, n=20); g.pin(28, 60, 3, 4, "steel", 0.4, x=9)
    g.rod((28, 53, 0), (28, 47, 0), 12.5, "steel", 0.8, n=28)
    # Charging handle, bolt
    g.top([(-7, -20, 3), (1, -21, 2), (5, -7, 3), (5, 7, 3), (1, 21, 2), (-7, 20, 3)], 14.5, 20.5, "alu", 1.2)
    g.lathe([(84, 9.6), (150, 9.6), (151, 8.4), (172, 8.4)], "bare", 0.6, part="bolt"); g.box(104, 122, 5, 10.4, 7, "steel", 0.8, part="bolt")
    # Butt
    g.loft([(2, 17, -23, 14, 5), (-20, 17.5, -27, 17, 5), (-120, 17, -64, 18.5, 5), (-245, 16, -108, 20, 5), (-258, 16, -112, 20, 5)], "poly", 1.0)
    g.loft([(-257.5, 17, -113, 20.6, 5), (-267, 16, -112, 20.6, 5), (-270, 13, -109, 18.5, 5)], "rubber", 0.6)
    for i in range(16): g.box(-271.0, -269, 8 - i * 7.2, 11 - i * 7.2, 33, "rubber", 0.4)
    swivel(g, -225, -101)
    # Grip and guard
    grip = g.loft([(-36, -22, -55, 13, 3.0), (0, -20, -56, 14.6, 3.2), (55, -23, -50, 14.0, 3.2), (112, -20, -56, 14.4, 3.2)], "poly", 0.0)
    for q in grip.data.vertices: # drawn lying, then stood up and raked back
        u, v = q.co.z, q.co.y
        q.co.z = 27 + (v + 38) * 1.36 - (u + 36) * 0.33; q.co.y = -30 - (u + 36) * 0.76
    g.strip([(47, -46), (45, -72, 8), (66, -76, 20), (99, -74)], 11, 3.2, "alu", 0.9)
    trigger(g, 66, -46)
    # Handguard with cooling holes
    prof = [(204, 27.0)]
    for i in range(30):
        u = 207 + i * 9.6; r = 27.4 - i * 0.10
        prof += [(u, r - 1.6), (u + 3.0, r - 1.6), (u + 4.4, r), (u + 8.2, r)]
    prof += [(497, 24)]
    hg = g.lathe(prof, "poly", 0.5, n=36, angle=25, seg=1)
    for i in range(11):
        for x in (-7, 7):
            for top in (1, -1):
                g.cut(hg, g.rod((238 + i * 23, top * 15, x), (238 + i * 23, top * 32, x), 3.6, "dark", 0, n=12))
    g.lathe([(204, 23), (496, 20)], "dark", 0, n=24)
    g.lathe([(184, 18), (190, 26), (197, 30), (205, 30), (207, 27)], "alu", 1.0, n=40)
    g.lathe([(496, 24.8), (501, 24.8), (503, 21)], "steel", 0.8, n=36)
    # Barrel, front sight tower, flash hider
    g.lathe([(190, 9), (690, 9)], "park", 0.4); g.rod((186, 14, 0), (520, 15.5, 0), 2.4, "steel", 0)
    fs = g.side([(503, -9), (503, 10, 4), (513, 60, 5), (516, 74, 2), (531, 74, 2), (534, 60, 5), (556, 14, 10), (560, 10), (560, -9)], 15, "park", 1.4)
    g.cut(fs, g.side([(512, 18, 3), (518, 50, 4), (528, 50, 4), (542, 18, 5)], 30, bevel=0), g.box(505, 545, 53, 90, 8.6, bevel=0))
    for u in (508, 551): g.lathe([(u - 6, 12.6), (u + 6, 12.6)], "park", 0.9)
    g.rod((523, 50, 0), (523, 57, 0), 3.6, "steel", 0.5); g.rod((523, 56, 0), (523, 66, 0), 1.4, "steel", 0.15, n=12)
    g.box(538, 556, -22, -8, 9, "park", 1.2); swivel(g, 512, -14)
    fh = bullet_hole(g, g.lathe([(686, 9.4), (690, 11), (728, 11), (731, 9.8)], "park", 0.5), 731, 3.6, deep=38)
    for k in range(5):
        a = math.radians(18 + k * 36)
        g.cut(fh, g.rod((700, math.sin(a) * 4, math.cos(a) * 4), (700, math.sin(a) * 16, math.cos(a) * 16), 1.6, bevel=0, n=10), g.rod((720, math.sin(a) * 4, math.cos(a) * 4), (720, math.sin(a) * 16, math.cos(a) * 16), 1.6, bevel=0, n=10))
    stanag(g)
    return g

def stanag(g):
    pts = [(104, -34), (103, -98, 60), (112, -160, 90), (124, -196, 1), (186, -178, 1), (172, -134, 120), (163, -90, 60), (162, -34)]
    g.side(pts, 22.5, "alu", 1.6, part="mag")
    for s in (1, -1):
        for k in (0.24, 0.5, 0.76):
            a = (104 + 58 * k, -84); b = (106 + 58 * k, -120); c = (119 + 60 * k, -184 + 14 * k)
            g.strip([a, (b[0], b[1], 60), c], 1.8, 4.5, "alu", 0.7, x=s * 11.4, part="mag")
    g.turn(g.box(120, 188, -192, -186, 25.5, "alu", 1.2, part="mag"), 16, 122, -192)
    cartridge(g, 132, -30, 3, part="mag"); cartridge(g, 132, -36, -3, part="mag")

# ------------------------------------------------------------------ the eastern family

def ak_receiver(g, rear=0):
    rec = g.side([(0, -43, 2), (0, 2, 2), (262, 2), (262, -43, 3), (212, -43, 1), (145, -43, 1)], 31, "blued", 1.4)
    g.cut(rec, g.side([(148, -36), (148, -60), (211, -60), (211, -36)], 25, bevel=0))
    for s in (1, -1):
        g.side([(6, -2, 1), (258, -2, 1), (258, -7, 1), (6, -7, 1)], 2.2, "blued", 0.7, x=s * 16) # rail the cover sits on
        g.cut(g.side([(158, -20, 9), (204, -20, 9), (204, -36, 9), (158, -36, 9)], 1.8, "blued", 0.8, x=s * 15.9), g.side([(163, -24, 6), (199, -24, 6), (199, -32, 6), (163, -32, 6)], 8, bevel=0, x=s * 17))
        for u, v in ((12, -14), (12, -34), (238, -12), (252, -28), (238, -36), (72, -22), (100, -22), (50, -36)):
            g.rod((u, v, s * 15), (u, v, s * 16.6), 2.9, "blued", 0.7, n=14)
    # Cover with its ribs, over the rounded back
    cov = g.front([(-15, 0), (15, 0), (15.4, 10, 6), (9, 23, 9), (-9, 23, 9), (-15.4, 10, 6)], 4, 214, "blued", 0.9)
    g.cut(cov, g.box(96, 190, -6, 9, 12, x=17, bevel=0))
    for u in (36, 64, 92, 120, 148, 176):
        g.front([(-15.9, 1), (15.9, 1), (16.2, 10.4, 6), (9.4, 23.9, 9), (-9.4, 23.9, 9), (-16.2, 10.4, 6)], u, u + 8, "blued", 0.8) if u < 90 else g.front([(-15.9, 1), (-15.9, 10.4, 6), (-9.4, 23.9, 9), (9.4, 23.9, 9), (14.6, 14.5), (0, 12)], u, u + 8, "blued", 0.8)
    g.box(-3, 8, 4, 13, 8, "steel", 1.2)
    # Bolt carrier and handle
    g.lathe([(98, 10), (205, 10)], "bare", 0.6, 3, 2.5, part="bolt", n=24)
    g.side([(168, 0, 2), (184, 0, 2), (182, 9, 2), (170, 9, 2)], 12, "steel", 1.2, x=16, part="bolt")
    g.rod((175, 4, 18), (180, 7, 34), 5.0, "steel", 1.0, r2=4.0, part="bolt"); g.rod((180, 7, 33), (182, 8, 39), 5.6, "steel", 1.6, part="bolt")
    # Safety lever along the right side
    g.pin(72, -14, 7, 4, "steel", 0.7, x=17)
    g.side([(66, -9, 4), (80, -9, 3), (150, -2, 2), (196, 3, 3), (196, -4, 2), (150, -10, 3), (80, -20, 4), (66, -20, 4)], 1.8, "blued", 0.5, x=18.2)
    g.rod((186, -1, 18), (186, -1, 22), 3.2, "blued", 0.8)
    # Grip, trigger, guard, magazine catch
    g.strip([(58, -44), (58, -72, 10), (128, -74, 10), (136, -44)], 14, 2.2, "blued", 0.7)
    g.side([(131, -44), (145, -44), (142, -66, 3), (135, -76, 2), (131, -74, 2)], 12, "steel", 1.0)
    trigger(g, 88, -43)

def ak_grip(g, mat):
    return g.side([(16, -42), (56, -42), (52, -60, 12), (34, -98, 40), (22, -140, 6), (-16, -132, 8), (-6, -98, 40), (12, -62, 14)], 28, mat, 8.0, seg=5)

def ak_magazine(g, low, mat):
    """`low` is how far it reaches below the bore."""
    deep = -low; n = 12; back, front = [], []
    for i in range(n + 1):
        t = i / n; v = -30 - (deep - 30) * t; bend = 56 * ((deep - 30) / 200) ** 1.6 * t ** 1.7
        back.append((149 + bend, v + 0)); front.append((213 + bend * 0.93, v + 20 * t ** 1.2))
    body = g.side(back + front[::-1], 26, mat, 3.0, part="mag", seg=3, angle=50)
    for s in (1, -1):
        for a, w in ((0.30, 5), (0.68, 5)):
            g.strip([(p[0] + (q[0] - p[0]) * a, p[1] + (q[1] - p[1]) * a) for p, q in list(zip(back, front))[4:-1]], 1.6, w, mat, 0.7, x=s * 13.2, part="mag")
    p, q = back[-1], front[-1]
    d = math.degrees(math.atan2(q[1] - p[1], q[0] - p[0])); L = math.dist(p, q)
    g.turn(g.box(p[0] - 2, p[0] + L + 3, p[1] - 4, p[1] + 5, 29, mat, 2.0, part="mag"), d, p[0], p[1])
    g.box(209, 219, -48, -38, 13, "steel", 1.0, part="mag"); g.box(143, 151, -52, -42, 11, "steel", 1.0, part="mag")
    cartridge(g, 180, -26, 3, 39, 5.0, 24, part="mag")

def ak_front(g, hand, gas, muzzle, front, wood, thick=9.5, bulge=0.0):
    """Rear sight block, handguards to `hand`, gas block at `gas`, front sight at `front`."""
    g.side([(212, -8), (212, 24, 3), (222, 28, 3), (240, 33, 3), (290, 34, 3), (296, 26, 3), (296, -8)], 23, "blued", 1.6)
    leaf = g.turn(g.box(228, 292, 34, 38, 15, "steel", 0.8), -4, 292, 36)
    n = g.side([(227, 34), (231, 34), (231, 48.6), (227, 48.6)], 17, "steel", 0.4)
    g.cut(n, g.front([(-2.4, 44.5), (2.4, 44.5), (2.4, 60), (-2.4, 60)], 220, 240, bevel=0))
    g.box(242, 252, 33, 41, 20, "steel", 1.0)
    g.lathe([(215, 15), (268, 15), (270, thick), (muzzle, thick)], "blued", 0.5)
    lo = g.loft([(264, 8, -36, 19, 3.6), (285, 9, -39, 22 + bulge, 3.4), (325, 9, -39 - bulge, 23 + bulge, 3.0), (hand - 25, 9, -35, 21, 3.4), (hand, 8, -31, 18.5, 3.6)], wood, 1.2)
    for s in (1, -1): # finger groove
        g.cut(lo, g.side([(290, -8, 6), (hand - 25, -8, 6), (hand - 25, -19, 6), (290, -19, 6)], 6, bevel=0, x=s * (23.5 + bulge)))
    g.loft([(296, 36, 9.5, 15.5, 3.0), (308, 39, 9.5, 18, 2.6), (hand - 22, 38, 9.5, 17.5, 2.6), (hand - 2, 35, 9.5, 15, 3.0)], wood, 1.0)
    g.front([(-19.5, 6), (19.5, 6), (20, -30, 9), (-20, -30, 9)], hand - 1, hand + 9, "blued", 1.4)
    g.lathe([(272, 9), (gas + 12, 9)], "blued", 0.6, 23, n=24)
    g.lathe([(hand - 2, 11.5), (hand + 6, 11.5)], "blued", 0.8, 23, n=24)
    gb = g.side([(gas - 6, -13, 3), (gas - 10, 18), (gas + 4, 33, 4), (gas + 18, 33, 5), (gas + 34, 12, 6), (gas + 34, -13, 3)], 20, "blued", 2.2)
    g.wire([(gas + 10, -13, -4), (gas + 10, -17, -12), (gas + 10, -30, -12), (gas + 10, -33, -8), (gas + 10, -33, 8), (gas + 10, -30, 12), (gas + 10, -17, 12), (gas + 10, -13, 4)], 1.6, "steel")
    # Front sight: a post in a hood
    b = g.side([(front - 18, -13, 3), (front - 18, 10, 4), (front - 8, 30, 6), (front - 8, 38), (front + 8, 38), (front + 9, 30, 6), (front + 20, 10, 4), (front + 20, -13, 3)], 17, "blued", 1.8)
    hood = g.ring(front, 46, 8.6, 11.0, 13, "blued", 0.6, n=32)
    g.cut(hood, g.box(front - 20, front + 20, 53, 70, 8, bevel=0))
    g.rod((front, 36, 0), (front, 41, 0), 3.2, "steel", 0.5); g.rod((front, 40, 0), (front, 48, 0), 1.45, "steel", 0.15, n=12)
    g.rod((hand, -19, 0), (front + 16, -15.5, 0), 2.6, "steel", 0.3); g.lathe([(front + 14, 3.6), (front + 26, 3.6)], "steel", 0.7, -15.5)

def ak_butt(g, mat, butt=-245, club=False):
    if club:
        st = g.loft([(2, -4, -42, 14, 4), (-28, -6, -43, 16, 3), (-80, -10, -52, 18.5, 2.8), (-135, -16, -92, 20, 3), (-180, -20, -138, 20.5, 3.4), (butt, -22, -142, 20, 3.6)], mat, 1.2)
    else:
        st = g.loft([(2, -4, -42, 14, 4), (-28, -6, -43, 16, 3), (-85, -10, -62, 18.5, 2.8), (-170, -17, -100, 19.5, 3), (butt, -23, -136, 20, 3.4)], mat, 1.2)
        for s in (1, -1): # the long groove in the side
            g.cut(st, g.side([(-92, -34, 8), (-205, -56, 8), (-207, -74, 8), (-94, -50, 8)], 8, bevel=0, x=s * 20))
    lo = -142 if club else -136
    g.side([(butt + 1, -20, 3), (butt - 5, -23, 4), (butt - 5, lo, 6), (butt + 1, lo - 1, 2)], 38, "blued", 1.8)
    g.rod((butt - 4.6, -75, 0), (butt - 6, -75, 0), 9, "steel", 0.6, n=24)
    for v in (-42, -118): g.rod((butt - 4, v, 0), (butt - 6.2, v, 0), 4.5, "steel", 0.7)
    g.box(-40, 0, -8, -3, 12, "blued", 1.0)
    swivel(g, butt + 42, lo + 14 if club else -120, 24, 14)

def curved_rifle():
    g = Gun("curved_rifle", 205)
    ak_receiver(g); ak_grip(g, "bakelite"); ak_butt(g, "laminate"); ak_magazine(g, -232, "bakelite")
    ak_front(g, 400, 420, 640, 609, "laminate")
    # The big two-chamber muzzle brake
    br = bullet_hole(g, g.lathe([(622, 11.5), (636, 11.5), (638, 13.2), (700, 13.2), (702, 12)], "blued", 0.6, n=32), 702, 4.2, deep=60)
    for a, b in ((655, 668), (680, 692)):
        for s in (1, -1): g.cut(br, g.box(a, b, -8, 8, 9, x=s * 12, bevel=0))
    return g

def heavy_curved_rifle():
    g = Gun("heavy_curved_rifle", 205)
    ak_receiver(g); ak_grip(g, "bakelite"); ak_butt(g, "laminate", -212, True); ak_magazine(g, -286, "bakelite")
    ak_front(g, 428, 480, 822, 786, "laminate", 10.5, 2.0)
    fh = bullet_hole(g, g.lathe([(818, 10.5), (822, 11.5), (846, 12.0), (848, 11)], "blued", 0.5), 848, 5.0, deep=30)
    for k in range(5):
        a = math.radians(18 + 72 * k); g.cut(fh, g.rod((836, math.sin(a) * 5, math.cos(a) * 5), (836, math.sin(a) * 16, math.cos(a) * 16), 2.0, bevel=0, n=10))
    g.lathe([(742, 14), (760, 14)], "blued", 1.0); g.side([(744, -8), (758, -8), (757, -24, 3), (745, -24, 3)], 16, "blued", 1.6)
    bipod(g, 751, -20, 255, 18, "blued", "ski", 6.4, 6)
    return g

def scoped_curved():
    g = Gun("scoped_curved", 192)
    rec = g.side([(0, -43, 2), (0, 2, 2), (285, 2), (285, -40, 3), (150, -43, 1)], 32, "blued", 1.4)
    for s in (1, -1):
        g.side([(6, -2, 1), (280, -2, 1), (280, -8, 1), (6, -8, 1)], 2.4, "blued", 0.7, x=s * 16.6)
        g.side([(168, -16, 5), (232, -16, 5), (232, -34, 5), (168, -34, 5)], 1.6, "blued", 0.6, x=s * 16.4)
        for u, v in ((14, -16), (100, -22), (74, -22), (262, -14), (262, -32)): g.rod((u, v, s * 15), (u, v, s * 17), 3.2, "blued", 0.7, n=14)
    cov = g.front([(-15.5, 0), (15.5, 0), (16, 10, 6), (9, 24, 9), (-9, 24, 9), (-16, 10, 6)], 4, 236, "blued", 0.9)
    g.cut(cov, g.box(110, 212, -6, 9, 12, x=17.5, bevel=0))
    g.lathe([(112, 10), (226, 10)], "bare", 0.6, 3, 2.5, part="bolt", n=24)
    g.side([(188, 0, 2), (204, 0, 2), (202, 9, 2), (190, 9, 2)], 12, "steel", 1.2, x=16, part="bolt")
    g.rod((196, 4, 18), (201, 7, 34), 5.0, "steel", 1.0, r2=4.0, part="bolt"); g.rod((201, 7, 33), (203, 8, 39), 5.6, "steel", 1.6, part="bolt")
    g.pin(80, -14, 7, 4, "steel", 0.7, x=17.4)
    g.side([(74, -9, 4), (90, -9, 3), (180, -3, 3), (180, -11, 3), (90, -20, 4), (74, -20, 4)], 1.8, "blued", 0.5, x=18.4)
    g.strip([(56, -44), (58, -74, 12), (130, -76, 12), (138, -44)], 14, 2.4, "blued", 0.7); trigger(g, 92, -43)
    g.side([(144, -43), (158, -43), (155, -64, 3), (148, -72, 2), (144, -70, 2)], 12, "steel", 1.0)
    # Skeleton butt with the thumb hole
    st = g.side([(8, -8, 4), (8, -42), (54, -43), (50, -62, 14), (24, -108, 30), (14, -142, 7), (-22, -138, 8), (-28, -128, 10), (-60, -118, 20), (-245, -134, 6), (-258, -132, 4), (-262, -10, 8), (-240, -6, 10), (-60, -9, 20)], 37, "laminate", 9.0, seg=5)
    g.cut(st, g.side([(-12, -34, 12), (-50, -36, 14), (-232, -30, 9), (-236, -108, 9), (-70, -96, 14), (-22, -112, 12), (-8, -80, 30)], 80, bevel=0))
    g.loft([(-262, -8, -134, 18, 3.6), (-272, -10, -132, 17, 3.6), (-275, -14, -128, 15, 3.6)], "rubber", 0.6)
    g.loft([(-78, 0, -20, 14, 2.8), (-90, 14, -22, 18, 2.6), (-190, 14, -22, 18, 2.6), (-202, 0, -20, 14, 2.8)], "olive", 0) # cheek pad
    # Handguards with slots
    g.lathe([(280, 15), (300, 15), (302, 10.5), (560, 10), (868, 8.6)], "blued", 0.5)
    for s in (1, -1):
        h = g.loft([(290, 31, -30, 13, 3.2), (310, 33, -33, 14, 2.8), (520, 30, -28, 12, 2.8), (540, 28, -26, 11, 3.2)], "laminate", 1.2, x=s * 12)
        for i in range(6): g.cut(h, g.side([(330 + i * 33, 4, 3.5), (350 + i * 33, 4, 3.5), (350 + i * 33, -5, 3.5), (330 + i * 33, -5, 3.5)], 80, bevel=0))
    g.box(300, 530, -20, 20, 14, "dark", 0)
    g.front([(-23, -30, 8), (23, -30, 8), (23, 31, 8), (-23, 31, 8)], 282, 292, "blued", 1.6); g.front([(-22, -27, 8), (22, -27, 8), (22, 29, 8), (-22, 29, 8)], 538, 550, "blued", 1.6)
    g.lathe([(545, 9), (598, 9)], "blued", 0.8, 22, n=24)
    g.side([(560, -12, 3), (560, 24, 4), (568, 34, 4), (592, 34, 4), (604, 12, 6), (604, -12, 3)], 19, "blued", 2.2)
    # Front sight and the long slotted flash hider
    g.side([(806, -12, 3), (806, 10, 4), (814, 28, 5), (814, 36), (830, 36), (831, 28, 5), (842, 10, 4), (842, -12, 3)], 16, "blued", 1.8)
    g.cut(g.ring(822, 44, 8.6, 11, 13, "blued", 0.6), g.box(800, 840, 51, 70, 8, bevel=0)); g.rod((822, 34, 0), (822, 46, 0), 1.1, "steel", 0.15, n=12)
    fh = bullet_hole(g, g.lathe([(842, 10), (858, 12), (944, 12.4), (948, 11.4)], "blued", 0.6, n=32), 948, 5.2, deep=70)
    for k in range(5):
        a = math.radians(-90 + 72 * k); c, s_ = math.cos(a), math.sin(a)
        for u in range(878, 932, 4): g.cut(fh, g.rod((u, s_ * 6, c * 6), (u, s_ * 17, c * 17), 2.3, bevel=0, n=10))
    # Rear sight, still there under the telescope
    g.side([(238, 2), (238, 26, 3), (286, 32, 4), (296, 14, 6), (296, 2)], 22, "blued", 1.5); g.turn(g.box(244, 300, 32, 36, 14, "steel", 0.8), -3, 300, 34)
    # Telescope on its side bracket
    m = scope(g, 47, 78, 300, 16.5, 13.5, 19, 60, 50, "park", 0.42)
    g.side([(112, -34, 5), (196, -34, 5), (196, -8, 6), (184, 40, 14), (186, 62, 4), (124, 62, 4), (126, 40, 14), (112, -8, 6)], 9, "park", 2.0, x=-23)
    g.box(128, 182, 56, 72, 26, "park", 3.0, x=-13); g.box(106, 202, -26, -12, 9, "blued", 1.4, x=-18.5)
    g.pin(140, -24, 6, 12, "park", 1.0, x=-28); g.turn(g.box(138, 168, -28, -20, 4, "park", 1.4, x=-31), -12, 140, -24)
    # Magazine with its pressed ribs
    pts = [(166, -30), (167, -80, 40), (172, -116, 3), (238, -106, 3), (234, -72, 40), (233, -30)]
    g.side(pts, 25, "blued", 2.2, part="mag")
    for s in (1, -1):
        for k in (0.2, 0.5, 0.8): g.strip([(168 + 65 * k, -52), (170 + 65 * k, -84, 40), (174 + 65 * k, -103 + 8 * k)], 2, 7, "blued", 0.9, x=s * 12.6, part="mag")
        g.strip([(172, -72), (232, -68)], 2.1, 6, "blued", 0.9, x=s * 12.6, part="mag")
    g.turn(g.box(169, 240, -119, -113, 28, "blued", 1.4, part="mag"), 8.6, 170, -118)
    cartridge(g, 200, -26, 3, 54, 6.1, 24, part="mag")
    return g

# ------------------------------------------------------------------ the 7.62 mm marksman rifle of the west

def scoped_wood():
    g = Gun("scoped_wood", 143)
    # One-piece stock
    st = g.loft([(520, 2, -20, 15, 3.0), (500, 4, -26, 19, 2.8), (420, 4, -31, 21, 2.6), (260, 3, -40, 23, 2.8), (190, 3, -46, 23.5, 3.2), (60, 2, -47, 23.5, 3.0), (10, 0, -48, 21, 2.7), (-22, -10, -54, 17.5, 2.3), (-50, -21, -72, 17, 2.2), (-78, -26, -84, 17.5, 2.2), (-120, -24, -84, 20, 2.3), (-200, -28, -108, 21.5, 2.5), (-282, -34, -134, 21.5, 2.7)], "walnut", 1.0, n=36)
    g.cut(st, g.box(84, 178, -80, 20, 27, bevel=0), g.box(-20, 212, -12, 20, 31, bevel=0))
    g.side([(-281, -33, 3), (-287, -36, 4), (-289, -132, 5), (-281, -135, 2)], 42, "steel", 2.0)
    g.box(-290.4, -288, -110, -62, 26, "steel", 1.0)
    g.box(-280, -262, -34, -31, 26, "steel", 1.0)
    # Receiver
    g.side([(0, -14), (0, 12, 6), (22, 17, 3), (40, 17, 4), (44, 10, 3), (150, 10, 3), (160, 17, 4), (214, 17, 4), (218, -14)], 30, "park", 1.8)
    g.lathe([(4, 13.6), (40, 13.6)], "park", 1.0, 4); g.lathe([(158, 15.5), (222, 15.5)], "park", 1.2, 2)
    b = g.box(46, 156, 2, 22, 21, "dark", 0)
    g.lathe([(48, 8.6), (150, 8.6), (152, 7.6), (164, 7.6)], "bare", 0.7, 8, part="bolt")
    g.box(126, 150, 6, 17, 24, "steel", 1.6, x=4, part="bolt")
    # Operating rod on the right with its hook
    g.side([(130, -10, 3), (170, -10, 3), (170, 6, 3), (130, 6, 3)], 6, "park", 1.4, x=20, part="bolt")
    g.rod((140, 0, 20), (138, 2, 40), 5.4, "park", 1.6, r2=4.4, part="bolt")
    g.wire([(168, -4, 20), (230, -9, 20), (262, -14, 15), (300, -18, 8), (560, -20, 3)], 4.4, "park", part="bolt", n=12)
    # Handguard, barrel, gas cylinder
    g.loft([(222, 20, 0, 18, 2.6), (240, 23, -2, 21, 2.3), (440, 19, -2, 18, 2.3), (498, 17, 0, 16, 2.4)], "plum", 0.8)
    for i in range(9): g.box(262 + i * 24, 274 + i * 24, 8, 24.6 - i * 0.55, 9, "dark", 1.5)
    g.lathe([(210, 13), (260, 12), (500, 9), (770, 8.2)], "park", 0.5)
    g.front([(-16, 4), (16, 4), (17, -24, 9), (-17, -24, 9)], 512, 522, "park", 1.4); g.lathe([(512, 13), (524, 13)], "park", 1.0)
    g.lathe([(560, 8), (566, 10.6), (648, 10.6), (650, 9), (662, 9)], "park", 0.8, -19); g.lathe([(655, 7), (676, 7)], "park", 1.0, -19, n=6)
    g.side([(566, -20), (566, 9, 4), (582, 11, 4), (582, -20)], 17, "park", 1.8); g.side([(628, -20), (628, 9, 4), (642, 11, 4), (642, -20)], 17, "park", 1.8)
    swivel(g, 540, -26); swivel(g, -232, -118)
    # Front sight and flash hider
    fh = bullet_hole(g, g.lathe([(730, 10.6), (742, 11.6), (760, 10.6), (820, 10.0), (823, 9)], "park", 0.6, n=30), 823, 4.6, deep=66)
    for k in range(5):
        a = math.radians(90 + 72 * k)
        for u in range(772, 812, 4): g.cut(fh, g.rod((u, math.sin(a) * 5, math.cos(a) * 5), (u, math.sin(a) * 15, math.cos(a) * 15), 1.9, bevel=0, n=10))
    g.side([(738, 8), (740, 15, 2), (764, 15, 2), (770, 8)], 10, "park", 1.0); g.side([(746, 14), (749, 30, 2), (756, 30, 2), (760, 14)], 1.9, "park", 0.3)
    for s in (1, -1): g.side([(744, 13), (747, 31, 4), (759, 31, 4), (763, 13)], 1.8, "park", 0.5, x=s * 7.5)
    g.side([(742, -9), (742, -20, 3), (760, -20, 3), (764, -9)], 8, "park", 1.0)
    # Trigger group
    g.box(20, 86, -52, -44, 20, "park", 1.6); g.box(176, 200, -50, -42, 20, "park", 1.6)
    g.strip([(18, -50), (18, -72, 12), (70, -76, 12), (84, -50)], 12, 3.4, "park", 1.0); trigger(g, 48, -48)
    g.side([(84, -48), (92, -48), (90, -70, 2), (84, -76, 2), (80, -72, 2)], 12, "park", 0.9)
    # Magazine
    g.side([(94, -20), (95, -136, 3), (168, -128, 3), (170, -20)], 25, "park", 2.0, part="mag")
    for s in (1, -1): g.side([(106, -54, 6), (106, -120, 6), (156, -114, 6), (156, -54, 6)], 2.0, "park", 0.9, x=s * 12.4, part="mag")
    g.turn(g.box(92, 171, -138, -132, 28, "park", 1.2, part="mag"), 6, 94, -136); cartridge(g, 134, -16, 3, 51, 6.0, 24, part="mag")
    # Telescope on a low mount
    scope(g, -12, 74, 300, 17.5, 12.7, 22, 58, 56, "blued", 0.46)
    g.side([(20, 12), (20, 40, 4), (52, 48, 3), (168, 48, 3), (196, 40, 4), (196, 14), (150, 24, 8), (60, 24, 8)], 14, "park", 2.0)
    g.side([(60, -6, 4), (60, 38, 4), (120, 38, 4), (120, -6, 4)], 5, "park", 1.2, x=-17); g.pin(90, 6, 10, 10, "park", 1.2, x=-24, n=24)
    for u in (62, 160):
        g.lathe([(u - 9, 16.2), (u + 9, 16.2)], "blued", 1.2, 74, n=32); g.box(u - 9, u + 9, 44, 64, 18, "blued", 1.4)
        for s in (1, -1): g.box(u - 9, u + 9, 71, 77, 9, "blued", 1.0, x=s * 17)
    return g

# ------------------------------------------------------------------ the belt-fed gun of the west

def belt_gun():
    g = Gun("belt_gun", 215)
    rec = g.side([(0, -40, 3), (0, 14, 3), (30, 24, 4), (326, 24, 3), (326, -40, 3)], 44, "park", 1.8)
    for s in (1, -1):
        g.box(8, 318, -14, -8, 3, "park", 1.0, x=s * 22.2)
        for u in (20, 60, 262, 300): g.rod((u, -28, s * 21), (u, -28, s * 23.4), 3.6, "park", 0.8, n=14)
        for u in (110, 200): g.rod((u, 6, s * 21), (u, 6, s * 23), 3.0, "park", 0.7, n=14)
    g.cut(rec, g.box(170, 236, -6, 12, 12, x=24, bevel=0))
    g.box(172, 234, -5, 11, 2, "bare", 0.6, x=17, part="bolt")
    # Cocking handle on the right
    g.rod((214, -20, 22), (214, -20, 38), 5, "steel", 1.0); g.side([(204, -26, 5), (224, -26, 5), (224, -14, 5), (204, -14, 5)], 26, "poly", 3.0, x=46)
    g.box(80, 214, -22, -18, 2.4, "dark", 0.4, x=22.4)
    # Feed cover with its rail, and the tray
    g.front([(-28, 22), (28, 22), (28, 34, 4), (20, 46, 6), (-20, 46, 6), (-28, 34, 4)], 96, 300, "park", 1.8)
    g.front([(-24, 24), (24, 24), (22, 38, 4), (-22, 38, 4)], 298, 326, "park", 1.4)
    g.box(110, 290, 44, 49, 20, "park", 1.0)
    for i in range(18): g.box(112 + i * 10, 117 + i * 10, 48, 52.4, 21, "park", 0.7)
    g.box(130, 236, 16, 24, 74, "park", 1.6, x=-12)
    g.pin(312, 30, 5, 50, "steel", 0.8)
    for s in (1, -1): g.box(98, 108, 26, 36, 8, "steel", 1.6, x=s * 29)
    # Rear sight on the cover
    g.box(98, 124, 44, 56, 24, "park", 1.6); g.ring(110, 72, 4.4, 6.8, 2.8, "steel", 0.4, n=28); g.box(108, 112, 54, 67, 8, "steel", 0.6)
    for s in (1, -1): g.side([(100, 54), (103, 80, 5), (117, 80, 5), (121, 54)], 2.6, "park", 0.8, x=s * 12)
    g.pin(112, 60, 7, 8, "steel", 0.8, x=17, n=20)
    # Butt
    g.loft([(4, 20, -38, 20, 4.5), (-14, 18, -34, 18, 4.0), (-60, 16, -36, 17, 3.6), (-120, 16, -70, 19, 3.6), (-190, 16, -106, 21, 4.0), (-222, 16, -112, 21, 4.4)], "poly", 1.2)
    g.loft([(-221, 17, -113, 21.6, 4.4), (-232, 15, -111, 21.6, 4.4), (-235, 11, -107, 19, 4.4)], "rubber", 0.6)
    for i in range(14): g.box(-236, -234, 4 - i * 8, 7.4 - i * 8, 34, "rubber", 0.4)
    g.wire([(-226, 14, -8), (-226, 20, -12), (-200, 21, -12), (-196, 18, -8)], 1.8, "steel"); swivel(g, -190, -104)
    # Grip
    grip = g.side([(26, -38), (72, -38), (66, -58, 14), (52, -98, 40), (42, -142, 7), (2, -136, 8), (10, -98, 40), (22, -60, 14)], 31, "poly", 8.5, seg=5)
    for i in range(7): g.box(11 + i * 1.5, 36 + i * 1.6, -124 + i * 8, -121 + i * 8, 32.4, "poly", 0.8)
    g.strip([(70, -40), (70, -68, 10), (118, -70, 12), (126, -40)], 15, 3.0, "park", 0.9); trigger(g, 88, -40)
    # Fore-end, gas tube, barrel with its fins
    fe = g.front([(-22, 8, 4), (22, 8, 4), (24, -20, 8), (17, -50, 12), (-17, -50, 12), (-24, -20, 8)], 326, 474, "poly", 2.0)
    for s in (1, -1):
        for i in range(5): g.cut(fe, g.side([(344 + i * 25, -8, 4), (358 + i * 25, -8, 4), (358 + i * 25, -30, 4), (344 + i * 25, -30, 4)], 10, bevel=0, x=s * 24))
    g.box(338, 466, -36, 2, 36, "dark", 0)
    g.lathe([(320, 15), (356, 15), (360, 12.6), (560, 11.4), (700, 9.4), (760, 9.2)], "park", 0.5)
    g.lathe([(330, 11), (560, 11), (562, 9), (580, 9)], "park", 0.7, -27)
    hs = g.front([(-17, 10, 5), (17, 10, 5), (15, 26, 7), (-15, 26, 7)], 372, 556, "park", 1.2)
    for i in range(12): g.cut(hs, g.box(382 + i * 14, 390 + i * 14, 18, 40, 60, bevel=0))
    g.side([(560, -40, 4), (560, 14, 5), (596, 14, 5), (596, -40, 4)], 22, "park", 2.2)
    # Carrying handle, folded to the right
    g.rod((352, 10, 8), (352, 30, 30), 5, "park", 0.8); g.rod((352, 30, 30), (366, 34, 34), 5, "park", 0.8); g.lathe([(364, 9), (372, 10.5), (450, 10.5), (458, 8)], "poly", 1.5, 34, 34, n=20)
    # Front sight, flash hider
    g.lathe([(604, 15), (628, 15)], "park", 1.2); fs = g.side([(604, 8), (608, 48, 4), (610, 60), (624, 60), (625, 48, 4), (630, 8)], 13, "park", 1.4)
    g.cut(g.ring(617, 71, 10.4, 13.2, 15, "park", 0.7, n=32), g.box(590, 640, 79, 100, 9, bevel=0)); g.rod((617, 58, 0), (617, 72, 0), 1.5, "steel", 0.15, n=12)
    fh = bullet_hole(g, g.lathe([(756, 9.4), (762, 11), (802, 11.4), (806, 10)], "park", 0.6), 806, 3.8, deep=38)
    for k in range(5):
        a = math.radians(18 + k * 36)
        for u in (774, 780, 786, 792): g.cut(fh, g.rod((u, math.sin(a) * 4, math.cos(a) * 4), (u, math.sin(a) * 16, math.cos(a) * 16), 1.7, bevel=0, n=10))
    bipod(g, 578, -36, 235, 20, "park", "flat", 6.5, 8)
    # Belt box and belt
    bx = g.side([(118, -50, 8), (118, -168, 10), (262, -168, 10), (262, -50, 8)], 78, "olive", 5.0, x=-20, part="mag", seg=3)
    g.side([(114, -44, 4), (114, -58, 4), (266, -58, 4), (266, -44, 4)], 82, "olive", 2.6, x=-20, part="mag")
    for i in range(4): g.side([(134 + i * 32, -70, 5), (150 + i * 32, -70, 5), (150 + i * 32, -156, 5), (134 + i * 32, -156, 5)], 2.4, "olive", 1.0, x=-59.6, part="mag")
    g.side([(176, -60, 4), (204, -60, 4), (204, -92, 4), (176, -92, 4)], 5, "olive", 1.6, x=-60, part="mag"); g.box(150, 230, -46, -38, 20, "park", 1.4, part="mag")
    for i in range(9): # links and rounds climbing into the feed
        t = i / 8; a = t * math.pi / 2; x, v = -62 + 40 * (1 - math.cos(a)), -44 + 74 * math.sin(a) - 1
        cartridge(g, 180, v, x, part="belt"); g.rod((172, v, x), (184, v, x), 5.5, "steel", 0.4, part="belt", n=12)
    return g

# ------------------------------------------------------------------ pistols

def pistol():
    g = Gun("pistol", 192, 78)
    # Frame
    fr = g.side([(-8, -8, 3), (-15, -15, 4), (0, -21, 7), (2, -40, 12), (-13, -110, 4), (38, -119, 4), (52, -52, 10), (58, -36, 4), (120, -33, 4), (148, -26, 5), (152, -14, 2), (152, -8)], 23, "alu", 2.2, seg=3)
    g.strip([(56, -34), (54, -58, 6), (62, -66, 6), (103, -66, 9), (114, -32, 6)], 11, 3.6, "alu", 1.2, seg=2)
    for s in (1, -1):
        gp = g.side([(5, -27, 6), (50, -28, 6), (46, -54, 14), (36, -110, 5), (-10, -103, 5), (4, -46, 20)], 5.6, "poly", 2.4, x=s * 12.2, seg=3)
        for u, v in ((23, -36), (6, -97)): screw(g, u + 2, v, s * 15.2, 3.6)
        for i in range(9):
            v = -46 - i * 5.1; b = (v + 40) * 0.21
            g.box(10 + b, 40 + b, v - 1.3, v + 1.3, 1.4, "poly", 0.5, x=s * 15.2)
        g.pin(112, -22, 3.2, 1.6, "steel", 0.5, x=s * 12.0)
    g.side([(72, -14, 3), (98, -14, 3), (98, -21, 2), (72, -21, 2)], 2.4, "steel", 0.8, x=-12.6); g.pin(51, -46, 4.4, 3, "steel", 0.8, x=-12.8)
    g.side([(8, -12, 3), (56, -14, 3), (56, -20, 3), (10, -19, 3)], 2.0, "steel", 0.7, x=-12.6)
    trigger(g, 78, -30, "steel", 26)
    # Slide, open on top so that the barrel shows
    sl = g.front([(-13, -10), (13, -10), (14, -4), (14, 5), (12, 14, 3), (8, 17, 3), (-8, 17, 3), (-12, 14, 3), (-14, 5), (-14, -4)], -2, 196, "park", 1.0, part="bolt")
    g.cut(sl, g.side([(70, 4, 3), (66, 30), (170, 30), (164, 4, 3)], 40, bevel=0), g.lathe([(60, 8.4), (200, 8.4)], n=24, bevel=0), g.box(-10, 188, -14, -1, 17, bevel=0))
    for s in (1, -1):
        for i in range(8): g.turn(g.box(12 + i * 4.6, 14.4 + i * 4.6, -7, 9, 1.6, "park", 0.4, x=s * 13.9, part="bolt"), -8, 12 + i * 4.6, 6)
        g.pin(6, 7, 6, 4, "steel", 1.0, x=s * 14.6, part="bolt"); g.turn(g.box(4, 26, 4, 9, 3.0, "steel", 1.1, x=s * 16, part="bolt"), 10, 6, 7)
    br = bullet_hole(g, g.lathe([(58, 7.8), (200, 7.4), (203, 6.8)], "steel", 0.6), 203, 4.5, deep=30); g.box(60, 92, -6, 12.6, 15, "steel", 1.4)
    g.lathe([(110, 5.0), (194, 5.0), (196, 4)], "steel", 0.5, -10)
    # Hammer and sights
    g.side([(-4, -4), (-16, 8, 4), (-18, 18, 3), (-10, 19, 3), (-4, 8, 4), (2, 2)], 7, "steel", 1.0)
    rs = g.side([(4, 16), (3, 23.5, 1), (12, 23.5, 1), (17, 16)], 18, "steel", 0.6, part="bolt"); g.cut(rs, g.front([(-1.9, 19.6), (1.9, 19.6), (1.9, 40), (-1.9, 40)], -10, 30, bevel=0))
    g.side([(180, 16), (183, 23.2, 1), (188, 23.2, 1), (192, 16)], 3.2, "steel", 0.4, part="bolt")
    for x, u in ((-5, 2.9), (5, 2.9), (0, 182.6)): g.rod((u + 1, 21.2, x), (u - 0.25, 21.2, x), 1.0, "white", 0, part="bolt", n=12)
    g.side([(-8, -98), (-11, -121, 3), (42, -124, 3), (38, -104)], 23, "poly", 2.0, part="mag"); g.side([(6, -20), (-7, -106), (32, -112), (46, -24)], 15, "steel", 1.0, part="mag")
    g.wire([(-12, -104, -5), (-16, -108, -5), (-16, -113, -3), (-16, -113, 3), (-16, -108, 5), (-12, -104, 5)], 1.4, "steel")
    return g

def pistol_small():
    g = Gun("pistol_small", 186, 80)
    fr = g.side([(-8, -8, 3), (-15, -14, 4), (0, -19, 7), (2, -36, 10), (-10, -98, 4), (36, -102, 4), (46, -48, 10), (52, -31, 4), (124, -24, 4), (134, -14, 3), (134, -8)], 20, "blued", 2.0, seg=3)
    g.strip([(50, -30), (50, -52, 7), (58, -59, 7), (92, -58, 10), (106, -26, 6)], 10, 3.4, "blued", 1.2)
    for s in (1, -1):
        g.side([(0, -23, 6), (46, -27, 6), (40, -54, 14), (33, -98, 5), (-12, -94, 6), (-2, -40, 20)], 7.0, "bakelite", 2.8, x=s * 11.6, seg=3)
        for i in range(11):
            v = -41 - i * 4.6; b = (v + 34) * 0.18
            g.box(4 + b, 37 + b, v - 1.2, v + 1.2, 1.4, "bakelite", 0.5, x=s * 15.1)
    screw(g, -11.5, -62, 0.6, 3)
    g.side([(40, -11, 3), (78, -11, 3), (78, -17, 2), (40, -17, 2)], 2.2, "blued", 0.8, x=-11)
    trigger(g, 70, -25, "blued", 24)
    sl = g.front([(-12, -10), (12, -10), (12, 7, 2), (8, 16, 7), (-8, 16, 7), (-12, 7, 2)], -6, 146, "blued", 1.0, part="bolt")
    g.cut(sl, g.box(66, 98, 4, 30, 16, x=6, bevel=0), g.lathe([(60, 6.8), (160, 6.8)], n=24, bevel=0))
    for s in (1, -1):
        for i in range(10): g.box(4 + i * 3.6, 5.8 + i * 3.6, -7, 8, 1.4, "blued", 0.4, x=s * 12, part="bolt")
    g.pin(4, 5, 4.6, 4, "steel", 0.8, x=-12.8, part="bolt"); g.turn(g.box(0, 18, 3, 7.4, 2.6, "steel", 1.0, x=-13.8, part="bolt"), 14, 4, 5)
    bullet_hole(g, g.lathe([(60, 6.4), (147, 6.4), (149, 5.8)], "bare", 0.6), 149, 4.5, deep=30)
    g.side([(-6, -2), (-15, 8, 4), (-17, 16, 3), (-9, 17, 3), (-4, 8, 4), (0, 2)], 6.5, "steel", 1.0)
    rs = g.side([(-2, 14), (-2, 21, 1), (6, 21, 1), (12, 14)], 15, "blued", 0.6, part="bolt"); g.cut(rs, g.front([(-1.6, 17.6), (1.6, 17.6), (1.6, 40), (-1.6, 40)], -10, 30, bevel=0))
    g.side([(126, 14), (130, 20.8, 1), (135, 20.8, 1), (142, 14)], 2.7, "blued", 0.4, part="bolt"); g.box(14, 124, 15.0, 16.6, 6, "blued", 0.4, part="bolt")
    g.side([(-10, -92), (-13, -104, 3), (50, -108, 5), (36, -96)], 20, "bakelite", 2.4, part="mag"); g.side([(6, -16), (-5, -94), (30, -98), (42, -22)], 13, "blued", 1.0, part="mag")
    return g

# ------------------------------------------------------------------ the bolt-action rifle

def bolt_rifle():
    g = Gun("bolt_rifle", 145)
    st = g.loft([(566, 6, -18, 13, 2.8), (540, 7, -22, 16, 2.6), (330, 8, -27, 19, 2.6), (220, 8, -36, 23, 2.8), (60, 6, -40, 23, 2.8), (10, 2, -42, 20, 2.5), (-24, -9, -46, 16.5, 2.2), (-56, -15, -58, 16.5, 2.2), (-90, -18, -72, 18, 2.3), (-180, -26, -100, 21, 2.5), (-296, -37, -132, 21.5, 2.7)], "walnut", 1.0, n=36)
    g.cut(st, g.box(-30, 222, -6, 30, 27, bevel=0), g.side([(-190, -52, 5), (-232, -58, 5), (-230, -72, 5), (-188, -66, 5)], 80, bevel=0))
    g.loft([(262, 18, 0, 17.5, 2.4), (290, 19, 0, 18.5, 2.3), (520, 15, 0, 15, 2.3), (536, 13, 0, 13.5, 2.4)], "walnut", 0.8)
    g.side([(-295, -36, 3), (-301, -40, 4), (-303, -130, 5), (-295, -133, 2)], 42, "blued", 2.0)
    # Receiver and bolt
    g.lathe([(158, 16), (214, 16), (220, 13), (262, 12), (290, 9.4), (770, 8.2), (772, 7.4)], "blued", 0.6)
    g.lathe([(6, 14.6), (50, 14.6)], "blued", 1.0); g.box(6, 214, -14, 0, 28, "blued", 1.4); g.box(50, 160, -2, 7, 5, "blued", 1.0, x=-13)
    g.side([(34, 10), (34, 21, 2), (52, 21, 2), (52, 10)], 24, "blued", 1.4)
    g.lathe([(16, 8.4), (166, 8.4)], "bare", 0.6, part="bolt"); g.box(70, 158, 3, 9.6, 8, "steel", 1.0, x=5, part="bolt")
    g.lathe([(-26, 7), (-20, 10), (6, 11.4), (16, 11)], "blued", 1.0, part="bolt"); g.box(-14, 6, 8, 22, 8, "blued", 1.2, part="bolt"); g.turn(g.box(-13, -9, 14, 24, 20, "blued", 1.2, x=-6, part="bolt"), 0, 0, 0)
    g.rod((27, 0, 8), (24, -8, 34), 5.0, "bare", 0.8, r2=4.2, part="bolt"); g.wire([(24, -8, 33), (23, -14, 42), (22, -26, 48)], 4.2, "bare", part="bolt", n=14)
    b = g.lathe([(13, 3), (15, 7), (19, 9.4), (25, 9.4), (29, 7), (31, 3)], "bare", 0, -30, 49.5, "bolt", n=20)
    # Sights
    g.lathe([(262, 14.4), (330, 13.6)], "blued", 0.8); lf = g.side([(268, 10), (268, 22, 3), (330, 17, 3), (330, 10)], 16, "blued", 1.0)
    g.turn(g.box(262, 336, 21, 25, 13, "blued", 0.7), 5, 336, 23); n = g.box(262, 266, 26, 38, 14, "blued", 0.5); g.cut(n, g.front([(-3.4, 45), (0, 34.6), (3.4, 45)], 250, 280, bevel=0)); g.box(284, 298, 18, 30, 19, "blued", 1.4)
    g.lathe([(738, 11), (764, 11)], "blued", 0.8); g.side([(740, 8), (742, 20, 2), (760, 20, 2), (764, 8)], 22, "blued", 0.8); g.side([(747, 16), (750, 38), (752, 38), (757, 16)], 2.2, "blued", 0.2)
    g.cut(g.ring(751, 28, 12.6, 14.4, 20, "blued", 0.5, n=32), g.box(730, 770, 6, 19, 40, bevel=0))
    bullet_hole(g, g.lathe([(764, 9.0), (773, 9.0)], "blued", 0.5), 773, 4.2, deep=30)
    # Bands, rod, trigger guard, floor plate
    for u, w, hw in ((352, 13, 20.6), (520, 20, 17.6)):
        t = 18.8 if u < 400 else 16.4; g.loft([(u, t + 0.8, -28.4 if u < 400 else -24.4, hw, 2.6), (u + w, t + 0.4, -28 if u < 400 else -24, hw - 0.3, 2.6)], "blued", 0.8, n=36)
    g.loft([(562, 6.8, -19, 14, 2.8), (578, 5, -17, 12, 2.8)], "blued", 0.8); g.rod((570, -11, 0), (724, -11, 0), 3.0, "steel", 0.5); g.box(566, 612, -20, -12, 9, "blued", 1.2)
    g.side([(84, -38), (90, -52, 4), (182, -50, 4), (196, -34)], 19, "blued", 1.8); g.strip([(4, -44), (22, -48, 5), (30, -68, 9), (72, -68, 9), (88, -46, 5)], 13, 3.6, "blued", 1.1); trigger(g, 46, -42, "blued")
    g.pin(-211, -62, 8.5, 38, "steel", 1.0, n=24)
    g.wire([(360, -28, -8), (360, -36, -14), (350, -44, -14), (350, -44, 14), (360, -36, 14), (360, -28, 8)], 1.8, "blued")
    return g

# ------------------------------------------------------------------ the hands that hold them

def turned(chain, deg, u, v):
    a = math.radians(deg); c, s = math.cos(a), math.sin(a)
    return [(u + (p[0] - u) * c + (p[1] - v) * s, v + (p[1] - v) * c - (p[0] - u) * s, *p[2:]) for p in chain]

def right_hand(g, u, v, deep=40, wide=15, tip=0.0, reach=0.0):
    """Closed round a grip whose top is at (u, v): `deep` from front to back, `wide` to either side. `tip`
    leans the hand forward for a stock without a pistol grip, `reach` moves the trigger finger."""
    f, b, w = u + deep * 0.5, u - deep * 0.5, wide
    lean = lambda d: d * -0.24 # the grip runs back as it goes down
    fingers = []
    for i, (d, r) in enumerate(((-24, 9.6), (-44, 9.3), (-62, 8.4))):
        s = lean(-d)
        fingers.append([(b + 12 + s, v + d + 2, w + 14, r + 1.6), (f - 2 + s, v + d + 1, w + 11, r + 0.9), (f + 9 + s, v + d, w - 3, r + 0.2), (f + 9 + s, v + d - 1, -w + 5, r), (f - 3 + s, v + d - 1, -w - 7, r - 0.4), (f - 15 + s, v + d, -w - 8, r - 1.4)])
    index = [(b + 14, v - 5, w + 13, 11.0), (f + 6, v - 2, w + 12, 9.9), (f + 30 + reach, v - 8, w + 3, 9.0), (f + 38 + reach, v - 10, 4, 8.4), (f + 34 + reach, v - 11, -7, 7.4)]
    thumb = [(b - 9, v - 16, w + 4, 14), (b - 8, v - 2, -2, 12.5), (b + 9, v + 2, -w - 9, 11.0), (f - 4, v - 5, -w - 11, 9.8), (f + 10, v - 10, -w - 9, 8.4)]
    s = lean(40)
    palm = [[(b + 12, v - 8, w + 9, 14.5), (b + 10 + lean(24), v - 26, w + 9, 14.5), (b + 9 + s, v - 46, w + 8, 14), (b + 9 + lean(60), v - 61, w + 7, 12.5)],
        [(b - 6, v - 16, w + 1, 15.5), (b - 9 + lean(28), v - 32, w + 4, 16), (b - 6 + s, v - 52, w + 4, 15)], [(b + 2, v - 12, w + 6, 15), (b - 2 + s, v - 50, w + 6, 15)]]
    wrist = [(b - 10 + s * 0.6, v - 32, w + 5, 19), (b - 40, v - 50, w + 10, 22.5), (b - 66, v - 66, w + 15, 24.5)]
    all_ = [turned(c, tip, u, v) for c in fingers + [index, thumb] + palm + [wrist]]
    g.flesh(all_, "glove", "right", tris=7000)
    a = turned(wrist, tip, u, v)[-1]
    sleeve(g, a, (a[0] - 235, a[1] - 150, a[2] + 95), "right")

def sleeve(g, a, elbow, part):
    p = lambda t: tuple(x + (y - x) * t for x, y in zip(a[:3], elbow))
    g.flesh([[(*p(-0.02), 30.5), (*p(0.05), 32.5), (*p(0.09), 31)]], "cloth", part, 2.4, 4, 1500)
    g.flesh([[(*p(0.08), 31.5), (*p(0.25), 38), (*p(0.55), 46), (*p(1.0), 52)]], "cloth", part, 3.2, 3, 5000, fold=0.045)

def left_hand(g, u, v, wide=24, high=30):
    """Under a fore-end whose lowest point is (u, v)."""
    w = wide; f = []
    for i, (d, r, l) in enumerate(((33, 9.4, 1.0), (12, 9.8, 1.08), (-9, 9.5, 1.02), (-29, 8.5, 0.85))):
        f.append([(u + d * 0.9 - 4, v - 15, -10, r + 1.8), (u + d, v - 13, w * 0.55, r + 1.0), (u + d + 2, v - 2, w + 5, r + 0.4), (u + d + 3, v + high * 0.42 * l, w + 9.5, r), (u + d + 3, v + high * 0.80 * l, w + 6.5, r - 1.3)])
    thumb = [(u - 34, v - 18, -22, 15), (u - 16, v - 6, -w - 5, 12.5), (u + 6, v + 10, -w - 10, 10.8), (u + 30, v + 19, -w - 9, 9.0)]
    palm = [[(u + 26, v - 17, -12, 12.5), (u - 26, v - 17, -12, 12.5)], [(u + 14, v - 18, -21, 13), (u - 32, v - 20, -21, 14.5)], [(u - 14, v - 19, -8, 14), (u - 40, v - 24, -16, 17)]]
    wrist = [(u - 36, v - 24, -17, 18.5), (u - 62, v - 38, -25, 22.5), (u - 86, v - 54, -33, 24.5)]
    g.flesh(f + [thumb] + palm + [wrist], "glove", "left", tris=7000)
    a = wrist[-1]; sleeve(g, a, (a[0] - 215, a[1] - 165, a[2] - 105), "left")

def left_hand_round(g, u, v, deep=40, wide=15):
    """Over the right hand on a pistol."""
    f, b, w = u + deep * 0.5, u - deep * 0.5, wide; out = []
    for d, r in ((-30, 9.4), (-49, 9.4), (-67, 8.6)):
        s = d * 0.24
        out.append([(b + 22 + s, v + d - 2, -w - 24, r + 2), (f + 8 + s, v + d - 1, -w - 19, r + 1.2), (f + 26 + s, v + d, -w + 1, r + 0.4), (f + 27 + s, v + d + 1, w + 3, r), (f + 14 + s, v + d + 2, w + 22, r - 0.4), (f - 4 + s, v + d + 3, w + 27, r - 1.4)])
    index = [(b + 24, v - 14, -w - 22, 11), (f + 12, v - 16, -w - 17, 10), (f + 29, v - 18, -w + 3, 9.4), (f + 30, v - 18, w + 2, 8.8), (f + 18, v - 16, w + 17, 7.8)]
    thumb = [(b + 8, v - 26, -w - 25, 14), (b + 24, v - 8, -w - 22, 12), (f + 12, v + 2, -w - 15, 10.2), (f + 34, v + 3, -w - 9, 8.6)]
    palm = [[(b + 18, v - 20, -w - 24, 13.5), (b + 8, v - 66, -w - 24, 13)], [(b + 4, v - 28, -w - 24, 15), (b - 6, v - 62, -w - 22, 15)]]
    wrist = [(b, v - 48, -w - 25, 18.5), (b - 26, v - 66, -w - 32, 22), (b - 52, v - 84, -w - 40, 24)]
    g.flesh(out + [index, thumb] + palm + [wrist], "glove", "left", tris=7000)
    a = wrist[-1]; sleeve(g, a, (a[0] - 230, a[1] - 135, a[2] - 95), "left")

def arms(name, z0, right, left, y0=18.0):
    g = Gun("arms_" + name, z0, y0)
    right_hand(g, **right)
    (left_hand_round if "deep" in left else left_hand)(g, **left)
    return g

ARMS = {
    "assault_rifle": dict(z0=200, right=dict(u=24, v=-46, deep=44), left=dict(u=370, v=-27, wide=27)),
    "curved_rifle": dict(z0=205, right=dict(u=36, v=-46, deep=40), left=dict(u=335, v=-39, wide=23, high=36)),
    "heavy_curved_rifle": dict(z0=205, right=dict(u=36, v=-46, deep=40), left=dict(u=345, v=-41, wide=25, high=36)),
    "scoped_curved": dict(z0=192, right=dict(u=33, v=-48, deep=42, wide=18), left=dict(u=400, v=-32, wide=25, high=36)),
    "scoped_wood": dict(z0=143, right=dict(u=-16, v=-34, deep=46, wide=17, tip=-44, reach=8), left=dict(u=345, v=-36, wide=22)),
    "belt_gun": dict(z0=215, right=dict(u=50, v=-44, deep=42, wide=16), left=dict(u=400, v=-50, wide=24, high=34)),
    "pistol": dict(z0=192, y0=78, right=dict(u=26, v=-32, deep=48, wide=15), left=dict(u=26, v=-32, deep=48, wide=15)),
    "pistol_small": dict(z0=186, y0=80, right=dict(u=24, v=-26, deep=46, wide=15), left=dict(u=24, v=-26, deep=46, wide=15)),
}

# ------------------------------------------------------------------ what is thrown, and what falls out

def frag():
    g = Gun("frag", 0, 0)
    g.lathe([(-32, 3), (-31, 9), (-27, 17), (-20, 25), (-10, 30.5), (0, 32), (10, 30.5), (20, 25), (27, 17), (30, 12)], "olive", 0, n=32); g.lathe([(-1.2, 32.5), (1.2, 32.5)], "olive", 0.4, n=32)
    g.lathe([(28, 12), (36, 12), (37, 9.6), (50, 9.6), (52, 8)], "steel", 0.7, n=20); g.box(46, 58, -6, 8, 12, "steel", 1.2)
    g.strip([(57, -4), (59, 12, 6), (40, 28, 14), (8, 37.5, 30), (-16, 34)], 12, 1.8, "steel", 0.5); g.wire([(52, 0, -8), (52, 0, 10)], 1.2, "steel")
    for o in [g.ring(52, 0, 9.4, 11.4, 2, "steel", 0.4, x=20, n=28)]: pass
    stand(g); return g

def smoke():
    g = Gun("smoke", 0, 0)
    g.lathe([(-62, 26), (-60, 31), (-57, 31), (-55, 29.5), (46, 29.5), (48, 31), (51, 31), (54, 26), (58, 14)], "grey", 0.6, n=36); g.lathe([(18, 29.9), (32, 29.9)], "white", 0.1, n=36)
    g.lathe([(56, 11), (74, 11), (76, 9)], "steel", 0.7, n=20); g.box(68, 80, -6, 8, 12, "steel", 1.2)
    g.strip([(79, -4), (80, 14, 6), (62, 33, 12), (10, 34.5, 30), (-10, 33)], 13, 1.8, "steel", 0.5); g.wire([(74, 0, -8), (74, 0, 10)], 1.2, "steel"); g.ring(74, 0, 9.4, 11.4, 2, "steel", 0.4, x=20, n=28)
    stand(g); return g

def stand(g):
    """Grenades stand upright in the game."""
    for ob in g.objs:
        for q in ob.data.vertices: q.co = (q.co.x, q.co.z, -q.co.y)

def brass():
    g = Gun("brass", 0, 0)
    c = g.lathe([(-22.5, 4.8), (-21.2, 4.8), (-20.9, 4.1), (-19.6, 4.1), (-19, 4.75), (13, 4.5), (17, 3.2), (22.5, 3.2)], "brass", 0.15, n=16)
    g.cut(c, g.lathe([(8, 2.7), (25, 2.7)], "dark", 0, n=12)); return g

ALL = [assault_rifle, curved_rifle, heavy_curved_rifle, scoped_curved, scoped_wood, belt_gun, pistol, pistol_small, bolt_rifle, frag, smoke, brass]

if __name__ == "__main__":
    out, only = sys.argv[1], sys.argv[2:]
    os.makedirs(out, exist_ok=True)
    for make in ALL:
        if only and make.__name__ not in only: continue
        print(make.__name__, flush=True)
        make().finish(os.path.join(out, make.__name__ + ".bin"))
    for name, how in ARMS.items():
        if only and "arms_" + name not in only: continue
        print("arms_" + name, flush=True)
        arms(name, **how).finish(os.path.join(out, "arms_" + name + ".bin"), 30.0)
