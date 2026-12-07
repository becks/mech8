# MECH8 v1.1: PCA9685 on the Cardenza side, 8 optocouplers, 8 MOSFET outputs on an isolated 12 V side.
# Logic side (CN2, 3V3, PCA9685, opto LEDs): net GND, y < 37.3.  12 V side: net PGND, y > 38.7.
import pcbnew, os, sys, json
HERE = os.path.dirname(os.path.abspath(__file__))
JLC = os.path.join(HERE, 'lib/jlc.pretty')
KLIB = '/Applications/KiCad/KiCad.app/Contents/SharedSupport/footprints'
OX, OY = 100.0, 100.0
W, H = 118.0, 82.0
NCH = 8
YISO = 38.0  # middle of the isolation gap

b = pcbnew.BOARD()
b.GetDesignSettings().SetCopperLayerCount(2)

def P(x, y):
    return pcbnew.VECTOR2I(pcbnew.FromMM(OX + x), pcbnew.FromMM(OY + y))

nets = {}
def net(name):
    if name not in nets:
        n = pcbnew.NETINFO_ITEM(b, name); b.Add(n); nets[name] = n
    return nets[name]

parts = []
def place(ref, lib, name, x, y, rot, padnets, value='', lcsc='', dnp=False):
    fp = pcbnew.FootprintLoad(lib, name)
    if fp is None:
        sys.exit('missing footprint %s/%s' % (lib, name))
    fp.SetReference(ref); fp.SetValue(value or name)
    b.Add(fp)
    fp.SetPosition(P(x, y)); fp.SetOrientationDegrees(rot)
    for pad in fp.Pads():
        n = padnets.get(pad.GetNumber())
        if n: pad.SetNet(net(n))
    fp.Reference().SetVisible(False); fp.Value().SetVisible(False)
    if dnp:
        fp.SetDNP(True); fp.SetExcludedFromBOM(True); fp.SetExcludedFromPosFiles(True)
    parts.append((ref, value or name, lcsc, name, dnp))
    return fp

def padxy(fp, num):
    for p in fp.Pads():
        if p.GetNumber() == str(num):
            v = p.GetPosition(); return (pcbnew.ToMM(v.x) - OX, pcbnew.ToMM(v.y) - OY)
    raise KeyError(num)

def track(pts, w, netname, layer=pcbnew.F_Cu):
    for (x1, y1), (x2, y2) in zip(pts, pts[1:]):
        t = pcbnew.PCB_TRACK(b)
        t.SetStart(P(x1, y1)); t.SetEnd(P(x2, y2)); t.SetWidth(pcbnew.FromMM(w)); t.SetLayer(layer)
        t.SetNet(net(netname)); t.SetLocked(True); b.Add(t)

def via(x, y, netname, d=0.7, drill=0.35):
    v = pcbnew.PCB_VIA(b)
    v.SetPosition(P(x, y)); v.SetWidth(pcbnew.FromMM(d)); v.SetDrill(pcbnew.FromMM(drill))
    v.SetNet(net(netname)); v.SetLocked(True); b.Add(v)

def text(s, x, y, size=1.0, bold=False, layer=pcbnew.F_SilkS):
    t = pcbnew.PCB_TEXT(b)
    t.SetText(s); t.SetPosition(P(x, y)); t.SetLayer(layer)
    t.SetTextSize(pcbnew.VECTOR2I(pcbnew.FromMM(size), pcbnew.FromMM(size)))
    t.SetTextThickness(pcbnew.FromMM(size * (0.2 if bold else 0.15))); b.Add(t)

def line(x1, y1, x2, y2, w=0.15, layer=pcbnew.F_SilkS):
    s = pcbnew.PCB_SHAPE(b); s.SetShape(pcbnew.SHAPE_T_SEGMENT)
    s.SetStart(P(x1, y1)); s.SetEnd(P(x2, y2)); s.SetLayer(layer); s.SetWidth(pcbnew.FromMM(w)); b.Add(s)

r = pcbnew.PCB_SHAPE(b); r.SetShape(pcbnew.SHAPE_T_RECT)
r.SetStart(P(0, 0)); r.SetEnd(P(W, H)); r.SetLayer(pcbnew.Edge_Cuts); r.SetWidth(pcbnew.FromMM(0.1)); b.Add(r)

HOLE = os.path.join(KLIB, 'MountingHole.pretty')
for i, (x, y) in enumerate([(3.5, 3.5), (W - 3.5, 3.5), (3.5, H - 3.5), (W - 3.5, H - 3.5)]):
    place('H%d' % (i + 1), HOLE, 'MountingHole_3.2mm_M3', x, y, 0, {}, 'M3', dnp=True)

# ======================= LOGIC SIDE (Cardenza) =======================
J3 = place('J3', JLC, 'CONN-SMD_4P-P1.00_SM04B-SRSS-TB-LF-SN', 40.0, 3.7, 180,
           {'1': 'SCL', '2': 'SDA', '3': 'VIN5', '4': 'GND'}, 'CN2 (JST SH)', 'C160404')
U2 = place('U2', JLC, 'SOT-23-5_L3.0-W1.7-P0.95-LS2.8-BL', 40.0, 10.0, 0,
           {'1': 'VIN5', '2': 'GND', '3': 'VIN5', '5': '3V3'}, 'ME6211C33', 'C82942')
C3 = place('C3', JLC, 'C0805', 36.3, 10.0, 90, {'1': 'GND', '2': 'VIN5'}, '1uF', 'C28323')
C4 = place('C4', JLC, 'C0805', 43.7, 10.0, 90, {'1': 'GND', '2': '3V3'}, '1uF', 'C28323')
R3 = place('R3', JLC, 'R0805', 36.3, 15.0, 90, {'1': 'LEDP33', '2': '3V3'}, '1k', 'C17513')
D2 = place('D2', JLC, 'LED0805-RD', 36.3, 19.0, 90, {'1': 'GND', '2': 'LEDP33'}, 'LED 3V3', 'C84256')

UX, UY = 67.0, 18.0
u1n = {'1': 'GND', '2': 'GND', '3': 'GND', '4': 'GND', '5': 'GND', '14': 'GND', '23': 'GND', '24': 'GND', '25': 'GND',
       '26': 'SCL', '27': 'SDA', '28': '3V3'}
for k in range(8):
    u1n[str(6 + k)] = 'PWM%d' % (k + 1)
    u1n[str(15 + k)] = 'X%d' % (k + 9)
U1 = place('U1', JLC, 'TSSOP-28_L9.7-W4.4-P0.65-LS6.4-TL', UX, UY, 90, u1n, 'PCA9685PW', 'C2678753')
C5 = place('C5', JLC, 'C0805', 61.0, 11.4, 90, {'1': '3V3', '2': 'GND'}, '100nF', 'C49678')
C6 = place('C6', JLC, 'C0805', 58.4, 11.4, 90, {'1': '3V3', '2': 'GND'}, '10uF', 'C15850')
R4 = place('R4', JLC, 'R0805', 50.0, 8.0, 0, {'1': 'SDA', '2': '3V3'}, '4.7k DNP', 'C17673', dnp=True)
R5 = place('R5', JLC, 'R0805', 50.0, 10.6, 0, {'1': 'SCL', '2': '3V3'}, '4.7k DNP', 'C17673', dnp=True)
HDR = os.path.join(KLIB, 'Connector_PinHeader_2.54mm.pretty')
J4 = place('J4', HDR, 'PinHeader_1x04_P2.54mm_Vertical', 10.0, 5.0, 90,
           {'1': 'GND', '2': '3V3', '3': 'SDA', '4': 'SCL'}, 'I2C test', dnp=True)
j5n = {str(k + 1): 'X%d' % (k + 9) for k in range(8)}; j5n.update({'9': '3V3', '10': 'GND'})
J5 = place('J5', HDR, 'PinHeader_1x10_P2.54mm_Vertical', 82.0, 5.0, 90, j5n, 'CH9-16', dnp=True)

# ======================= 12 V SIDE: input =======================
J1 = place('J1', JLC, 'DC-IN-TH_DC-005-A250', 10.5, 47.0, 0, {'1': 'VIN_RAW', '2': 'PGND'}, 'DC 5.5x2.5', 'C720558')
J2 = place('J2', JLC, 'CONN-TH_2P-P5.00_WJ500V-5.08-2P', 6.0, 62.0, 90, {'1': 'VIN_RAW', '2': 'PGND'}, '12V IN', 'C8465')
Q1 = place('Q1', JLC, 'SOIC-8_L4.9-W3.9-P1.27-LS6.0-BL', 19.0, 51.0, 0,
           {'1': 'V12P', '2': 'V12P', '3': 'V12P', '4': 'Q1G', '5': 'VIN_RAW', '6': 'VIN_RAW', '7': 'VIN_RAW', '8': 'VIN_RAW'},
           'AO4407A', 'C16072')
R1 = place('R1', JLC, 'R0805', 22.6, 55.0, 0, {'1': 'Q1G', '2': 'PGND'}, '10k', 'C17414')
F1 = place('F1', JLC, 'F1812', 19.0, 59.2, 0, {'1': 'V12P', '2': 'V12'}, 'PTC 3A hold', 'C20627123')
C1 = place('C1', JLC, 'CAP-TH_BD10.0-P5.00-D1.0-FD', 17.5, 71.0, 0, {'1': 'V12', '2': 'PGND'}, '1000uF 35V', 'C398835')
for it in list(C1.GraphicalItems()):
    if it.GetLayer() == pcbnew.F_CrtYd:
        C1.Remove(it)
cy = pcbnew.PCB_SHAPE(C1); cy.SetShape(pcbnew.SHAPE_T_CIRCLE); cy.SetLayer(pcbnew.F_CrtYd)
cy.SetWidth(pcbnew.FromMM(0.05)); cy.SetCenter(P(17.5, 71.0)); cy.SetEnd(P(22.75, 71.0)); C1.Add(cy)
C2 = place('C2', JLC, 'C0805', 23.4, 61.5, 0, {'1': 'V12', '2': 'PGND'}, '100nF 50V', 'C49678')
R2 = place('R2', JLC, 'R0805', 8.0, 70.4, 0, {'1': 'LEDP12', '2': 'V12'}, '4.7k', 'C17673')
D1 = place('D1', JLC, 'LED0805-RD', 8.0, 73.0, 180, {'1': 'PGND', '2': 'LEDP12'}, 'LED 12V', 'C84256')

# ======================= channels =======================
YT, YB = 75.0, 67.5
for n in range(1, NCH + 1):
    xc = 30.0 + 10.5 * (n - 1)
    o, g, la, pw, ea, em, cn = ('OUT%d' % n, 'G%d' % n, 'LA%d' % n, 'PWM%d' % n, 'OA%d' % n, 'OE%d' % n, 'OC%d' % n)
    # logic side: PWM -> 470R -> opto LED -> GND
    RI = place('R%d' % (40 + n), JLC, 'R0805', xc + 1.27, 30.8, 90, {'1': ea, '2': pw}, '470R', 'C17710')
    U = place('U%d' % (10 + n), JLC, 'OPTO-SMD-4_L4.4-W4.1-P2.54-LS7.0-TL', xc, YISO, 270,
              {'1': ea, '2': 'GND', '3': em, '4': cn}, 'EL357N(C)', 'C42379244')
    # 12 V side
    RT = place('R%d' % (50 + n), JLC, 'R0805', xc + 1.27, 45.2, 90, {'1': 'V12', '2': cn}, '4.7k', 'C17673')
    J = place('J%d' % (10 + n), JLC, 'CONN-TH_2P-P5.00_WJ500V-5.08-2P', xc, YT, 180, {'1': 'V12', '2': o}, 'OUT%d' % n, 'C8465')
    D = place('D%d' % (10 + n), JLC, 'SMA_L4.3-W2.6-LS5.2-RD', xc, 63.5, 180, {'1': 'V12', '2': o}, 'SS34', 'C8678')
    Q = place('Q%d' % (10 + n), JLC, 'SOT-23-3_L2.9-W1.3-P1.90-LS2.4-BR', xc - 2.2, 58.0, 90, {'1': g, '2': 'PGND', '3': o}, 'AO3400A', 'C20917')
    RG = place('R%d' % (10 + n), JLC, 'R0805', xc - 1.25, 53.6, 90, {'1': g, '2': em}, '100R', 'C17408')
    RP = place('R%d' % (20 + n), JLC, 'R0805', xc + 0.75, 53.6, 90, {'1': g, '2': 'PGND'}, '4.7k', 'C17673')
    RL = place('R%d' % (30 + n), JLC, 'R0805', xc + 3.1, 58.3, 0, {'1': la, '2': 'V12'}, '4.7k', 'C17673')
    L = place('D%d' % (20 + n), JLC, 'LED0805-RD', xc + 1.2, 60.8, 0, {'1': o, '2': la}, 'LED', 'C84256')

    ua, uk, ue, uc = padxy(U, 1), padxy(U, 2), padxy(U, 3), padxy(U, 4)
    ri1 = padxy(RI, 1)
    track([ri1, ua], 0.3, ea)
    track([uk, (uk[0], uk[1] - 2.3)], 0.4, 'GND'); via(uk[0], uk[1] - 2.3, 'GND')
    rt1, rt2 = padxy(RT, 1), padxy(RT, 2)
    track([uc, rt2], 0.3, cn)
    rg1, rg2, rp1, rp2 = padxy(RG, 1), padxy(RG, 2), padxy(RP, 1), padxy(RP, 2)
    track([ue, (ue[0], rg2[1] - 1.2), (rg2[0], rg2[1] - 0.6), rg2], 0.3, em)
    qd, qg, qs = padxy(Q, 3), padxy(Q, 1), padxy(Q, 2)
    da, dk = padxy(D, 2), padxy(D, 1)
    jp, jo = padxy(J, 1), padxy(J, 2)
    track([qd, da, (jo[0], jo[1] - 3.0), jo], 1.2, o)
    track([dk, (dk[0], YB)], 1.2, 'V12')
    track([(dk[0] - 0.6, YB), (dk[0] + 0.6, YB)], 1.0, 'V12')
    via(dk[0] - 0.6, YB, 'V12', 0.9, 0.45); via(dk[0] + 0.6, YB, 'V12', 0.9, 0.45)
    track([jp, (jp[0], YB)], 1.5, 'V12', pcbnew.B_Cu)
    track([rg1, qg], 0.4, g)
    track([rg1, rp1], 0.4, g)
    track([rp2, (rp2[0] + 1.3, rp2[1] - 0.9)], 0.4, 'PGND'); via(rp2[0] + 1.3, rp2[1] - 0.9, 'PGND')
    track([qs, (qs[0], qs[1] - 1.6)], 0.8, 'PGND'); track([qs, (qs[0] - 1.25, qs[1])], 0.8, 'PGND')
    via(qs[0], qs[1] - 1.6, 'PGND', 0.8, 0.4); via(qs[0] - 1.25, qs[1], 'PGND', 0.8, 0.4)
    rl1, rl2 = padxy(RL, 1), padxy(RL, 2)
    lk, lan = padxy(L, 1), padxy(L, 2)
    track([rt1, (xc + 4.1, rt1[1] + 0.8), rl2], 0.4, 'V12')
    track([rl2, (rl2[0], dk[1] - 0.6), (dk[0] + 0.6, dk[1] - 0.6)], 0.4, 'V12')
    track([lan, (lan[0], rl1[1]), rl1], 0.4, la)
    track([lk, (da[0], lk[1])], 0.4, o)
    text('OUT%d' % n, xc, 69.6, 0.8, bold=True)
    text('+', jp[0] + 1.6, 69.6, 1.0, bold=True)
    text('-', jo[0] - 1.6, 69.6, 1.0, bold=True)

# V12 bus (bottom), from C1 to the last channel
track([(17.5 - 2.54, YB), (30.0 + 10.5 * 7 + 2.8, YB)], 3.0, 'V12', pcbnew.B_Cu)
c1p = padxy(C1, 1)
track([c1p, (c1p[0], YB)], 2.5, 'V12', pcbnew.B_Cu)

# input path
j1p, j2p = padxy(J1, 1), padxy(J2, 1)
qd_pads = sorted(padxy(Q1, k) for k in (5, 6, 7, 8))
qs_pads = sorted(padxy(Q1, k) for k in (1, 2, 3))
track([qd_pads[0], qd_pads[-1]], 1.6, 'VIN_RAW')
track([(j1p[0], j1p[1] + 1.2), (16.0, j1p[1] + 1.2), qd_pads[0]], 2.0, 'VIN_RAW')
track([j2p, (14.6, j2p[1]), (14.6, 49.0), (j1p[0], j1p[1] + 1.4)], 2.0, 'VIN_RAW', pcbnew.B_Cu)
track([qs_pads[0], qs_pads[-1]], 1.2, 'V12P')
f1a, f1b = padxy(F1, 1), padxy(F1, 2)
track([qs_pads[1], (f1a[0], f1a[1] - 1.0)], 1.5, 'V12P')
track([f1b, (f1b[0], 63.0), (c1p[0] + 1.0, 68.5), c1p], 2.0, 'V12')
c2a, c2b = padxy(C2, 1), padxy(C2, 2)
track([c2a, (f1b[0], c2a[1])], 0.6, 'V12')
track([c2b, (c2b[0], c2b[1] + 1.5)], 0.6, 'PGND'); via(c2b[0], c2b[1] + 1.5, 'PGND')
q1g, r1a, r1b = padxy(Q1, 4), padxy(R1, 1), padxy(R1, 2)
track([q1g, (q1g[0], r1a[1]), r1a], 0.4, 'Q1G')
track([r1b, (r1b[0] + 1.4, r1b[1])], 0.4, 'PGND'); via(r1b[0] + 1.4, r1b[1], 'PGND')
r2a, r2b, d1k, d1a = padxy(R2, 1), padxy(R2, 2), padxy(D1, 1), padxy(D1, 2)
track([r2b, c1p], 0.4, 'V12')
track([d1a, (r2a[0], d1a[1] - 0.8), r2a], 0.4, 'LEDP12')
track([d1k, (d1k[0], d1k[1] + 1.5)], 0.4, 'PGND'); via(d1k[0], d1k[1] + 1.5, 'PGND')

# PCA9685 ties and logic GND vias
p = {k: padxy(U1, k) for k in range(1, 29)}
track([p[1], p[5]], 0.3, 'GND')
track([p[1], (p[1][0], p[1][1] + 2.2)], 0.4, 'GND'); via(p[1][0], p[1][1] + 2.2, 'GND')
track([p[14], (p[14][0], p[14][1] + 2.2)], 0.4, 'GND'); via(p[14][0], p[14][1] + 2.2, 'GND')
track([p[23], p[25]], 0.3, 'GND')
track([p[24], (p[24][0], p[24][1] - 2.4)], 0.4, 'GND'); via(p[24][0], p[24][1] - 2.4, 'GND')
for fp, num, dx, dy in [(C5, 2, 0, -1.3), (C6, 2, 0, -1.3), (U2, 2, 0, 1.6), (C3, 1, 0, 1.4), (C4, 1, 0, 1.4),
                        (D2, 1, 0, 1.4), (J3, 4, -1.2, 0.0)]:
    x, y = padxy(fp, num)
    track([(x, y), (x + dx, y + dy)], 0.4, 'GND'); via(x + dx, y + dy, 'GND')

# silkscreen
text('MECH8 v1.1', 98.0, 14.0, 1.6, bold=True)
text('PCA9685 @0x40 - 8 x 2A - 9-20V', 98.0, 17.0, 0.9)
text('opto-isolated: logic side / 12 V side', 98.0, 19.4, 0.8)
text('CN2', 34.2, 4.6, 0.8, bold=True)
text('GND 3V3 SDA SCL', 13.8, 8.0, 0.8)
text('CH9-16 (3V3 PWM)  3V3 GND', 93.4, 8.0, 0.8)
text('3V3', 39.2, 19.0, 0.8)
text('I2C', 13.0, 36.4, 0.9, bold=True)
text('12 V', 19.0, 40.4, 0.9, bold=True)
line(2.0, YISO, 22.0, YISO, 0.2)
text('12V IN', 6.0, 68.6, 1.0, bold=True)
text('+', 2.6, 64.6, 1.2, bold=True); text('-', 2.6, 59.4, 1.2, bold=True)
text('12V', 11.6, 75.6, 0.8)

pcbnew.SaveBoard(os.path.join(HERE, 'mech8_unrouted.kicad_pcb'), b)
json.dump(parts, open(os.path.join(HERE, 'parts.json'), 'w'))
print('ok', len(parts), 'parts')
