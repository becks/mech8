# 3D-printed bases for MECH8 v1.1: one for the MECH alone (beside the Cardenza), one for the MECH and a
# Raspberry Pi 4B side by side. Standoffs printed with the base, holes for heat-set inserts (or self-tapping screws:
# SELF_TAP). Base 3 mm, a 5 mm rim for stiffness, slots under the boards, recesses for 10 mm rubber feet.
# The Pi's SD-card end faces the MECH (pin 1 of its GPIO on that side); USB and Ethernet go out the right.
# Run: python bases.py  (needs manifold3d, numpy)
import os
import numpy as np
from manifold3d import Manifold, CrossSection, JoinType

HERE = os.path.dirname(os.path.abspath(__file__))
BASE, RIM_H, RIM_W, R = 3.0, 5.0, 2.0, 4.0      # plate, rim, corner radius
M, GAP = 3.0, 10.0                               # margin around the boards, gap MECH - Pi
MECH_W, MECH_H, MECH_UP = 118.0, 82.0, 10.0      # board size, standoff height (pins of the terminals underneath)
PI_W, PI_H, PI_UP = 85.0, 56.0, 8.0
MECH_HOLES = [(3.5, 3.5), (114.5, 3.5), (3.5, 78.5), (114.5, 78.5)]
PI_HOLES = [(3.5, 3.5), (61.5, 3.5), (3.5, 52.5), (61.5, 52.5)]
# hole diameter, depth: heat-set inserts (M3 x 5.7, M2.5 x 4) or self-tapping screws
HOLE = {False: {'m3': (4.0, 6.0), 'm25': (3.5, 5.0)}, True: {'m3': (2.6, 9.0), 'm25': (2.1, 7.0)}}
POST = {'m3': 7.5, 'm25': 6.5}


def rrect(w, h, r):
    return CrossSection.square((w - 2 * r, h - 2 * r)).translate((r, r)).offset(r, JoinType.Round, circular_segments=48)


def slots(x0, y0, x1, y1, h=5.0, pitch=9.0):
    out, y = [], y0
    while y + h <= y1:
        out.append(rrect(x1 - x0, h, h / 2 - 0.01).translate((x0, y)))
        y += pitch
    return out


def base(boards, name, self_tap):
    w = max(x + bw for x, y, bw, bh, *_ in boards) + M
    d = max(y + bh for x, y, bw, bh, *_ in boards) + M
    plate = Manifold.extrude(rrect(w, d, R), BASE)
    rim = Manifold.extrude(rrect(w, d, R) - rrect(w - 2 * RIM_W, d - 2 * RIM_W, R - RIM_W).translate((RIM_W, RIM_W)), RIM_H).translate((0, 0, BASE))
    body = plate + rim
    cuts = []
    for x, y, bw, bh, up, holes, kind, win in boards:
        for hx, hy in holes:
            # board coordinates have y down from the board's top edge (J4 / GPIO along the top)
            px, py = x + hx, y + bh - hy
            body += Manifold.cylinder(BASE + up, POST[kind] / 2, POST[kind] / 2, 48).translate((px, py, 0))
            dia, depth = HOLE[self_tap][kind]
            cuts.append(Manifold.cylinder(depth + 0.01, dia / 2, dia / 2, 32).translate((px, py, BASE + up - depth)))
        wx0, wy0, wx1, wy1 = win
        for s in slots(x + wx0, y + wy0, x + wx1, y + wy1):
            cuts.append(Manifold.extrude(s, BASE + 2).translate((0, 0, -1)))
    for fx, fy in [(9, 9), (w - 9, 9), (9, d - 9), (w - 9, d - 9)]:
        cuts.append(Manifold.cylinder(1.0, 5.3, 5.3, 48).translate((fx, fy, -0.01)))   # rubber feet, 10 mm
    for c in cuts:
        body -= c
    path = os.path.join(HERE, name + ('-autofilettanti' if self_tap else '-inserti') + '.stl')
    write_stl(body, path)
    print('%s: %.0f x %.0f x %.0f mm' % (os.path.basename(path), w, d, BASE + max(b[4] for b in boards)))


def write_stl(m, path):
    mesh = m.to_mesh()
    v, t = np.asarray(mesh.vert_properties)[:, :3], np.asarray(mesh.tri_verts)
    tri = v[t]
    n = np.cross(tri[:, 1] - tri[:, 0], tri[:, 2] - tri[:, 0])
    n /= np.linalg.norm(n, axis=1, keepdims=True) + 1e-12
    rec = np.zeros(len(t), dtype=[('n', '<f4', 3), ('v', '<f4', (3, 3)), ('a', '<u2')])
    rec['n'], rec['v'] = n, tri
    with open(path, 'wb') as f:
        f.write(b'MECH8 base'.ljust(80, b' '))
        f.write(np.uint32(len(t)).tobytes())
        f.write(rec.tobytes())


MECH_WIN = (14, 14, 104, 68)   # slots under the MECH, clear of the posts
PI_WIN = (10, 12, 75, 46)
mech = (M, M, MECH_W, MECH_H, MECH_UP, MECH_HOLES, 'm3', MECH_WIN)
pi = (M + MECH_W + GAP, M + MECH_H - PI_H, PI_W, PI_H, PI_UP, PI_HOLES, 'm25', PI_WIN)   # tops aligned
for st in (False, True):
    base([mech], 'base-mech', st)
    base([mech, pi], 'base-mech-pi4', st)
