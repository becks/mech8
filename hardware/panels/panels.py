# Sandwich for MECH8 v1.1: a top and a bottom panel, as copper-less "PCBs" (JLCPCB: FR4 1.6 mm,
# black mask, white silk) and as DXF for laser-cut acrylic. Same 118 x 82 mm and M3 holes as the board.
# Stack: bottom panel - M3 screw - 8 mm M-F standoff - board - 25 mm F-F standoff - top panel - M3 screw.
# A Raspberry Pi 4 rides on the top panel (M2.5 standoffs, 10 mm or more): its GPIO edge along the top, USB and
# Ethernet out of the right side, the output LEDs left in sight below it. The notch over J4 lets the I2C cable
# rise from J4 to the Pi's GPIO (pins 1/3/5/6). Screw the Pi to the panel before the panel goes on the stack.
import pcbnew, os
HERE = os.path.dirname(os.path.abspath(__file__))
OX, OY, W, H = 100.0, 100.0, 118.0, 82.0
HOLES = [(3.5, 3.5), (W - 3.5, 3.5), (3.5, H - 3.5), (W - 3.5, H - 3.5)]
XC = [30.0 + 10.5 * n for n in range(8)]          # channel columns
LED_CH = [(x + 1.2, 60.8) for x in XC]           # D21-D28
LED_12V, LED_3V3 = (8.0, 73.0), (36.3, 19.0)      # D1, D2
PI_X, PI_Y = 30.2, 2.0                            # Pi 4 corner: SD-card end, GPIO edge (85 x 56 mm)
PI_HOLES = [(PI_X + dx, PI_Y + dy) for dx in (3.5, 61.5) for dy in (3.5, 52.5)]  # M2.5; clear of the digits
J4_NOTCH = (7.5, 20.5, 8.5)                       # x from, x to, depth: J4's pins are at x 10-17.6, y 5

def P(x, y):
    return pcbnew.VECTOR2I(pcbnew.FromMM(OX + x), pcbnew.FromMM(OY + y))

def new_board():
    b = pcbnew.BOARD()
    b.GetDesignSettings().SetCopperLayerCount(2)
    return b

def poly(b, pts, layer=pcbnew.Edge_Cuts):
    for (x1, y1), (x2, y2) in zip(pts, pts[1:] + pts[:1]):
        s = pcbnew.PCB_SHAPE(b); s.SetShape(pcbnew.SHAPE_T_SEGMENT)
        s.SetStart(P(x1, y1)); s.SetEnd(P(x2, y2)); s.SetLayer(layer); s.SetWidth(pcbnew.FromMM(0.1)); b.Add(s)

def circle(b, x, y, d, layer=pcbnew.Edge_Cuts, w=0.1):
    s = pcbnew.PCB_SHAPE(b); s.SetShape(pcbnew.SHAPE_T_CIRCLE)
    s.SetCenter(P(x, y)); s.SetEnd(P(x + d / 2, y)); s.SetLayer(layer); s.SetWidth(pcbnew.FromMM(w)); b.Add(s)

def text(b, s, x, y, size=1.2, bold=True):
    t = pcbnew.PCB_TEXT(b)
    t.SetText(s); t.SetPosition(P(x, y)); t.SetLayer(pcbnew.F_SilkS)
    t.SetTextSize(pcbnew.VECTOR2I(pcbnew.FromMM(size), pcbnew.FromMM(size)))
    t.SetTextThickness(pcbnew.FromMM(size * (0.18 if bold else 0.13))); b.Add(t)

def line(b, x1, y1, x2, y2, w=0.25):
    s = pcbnew.PCB_SHAPE(b); s.SetShape(pcbnew.SHAPE_T_SEGMENT)
    s.SetStart(P(x1, y1)); s.SetEnd(P(x2, y2)); s.SetLayer(pcbnew.F_SilkS); s.SetWidth(pcbnew.FromMM(w)); b.Add(s)

# ---------------- top panel ----------------
# Open where hands go: the eight output terminals (bottom edge) and the 12 V screw terminal (left);
# the jack and CN2 are reached from the open sides. Holes over the LEDs.
t = new_board()
nx0, nx1, nd = J4_NOTCH
outline = [(0, 0), (nx0, 0), (nx0, nd), (nx1, nd), (nx1, 0), (W, 0), (W, H), (110.5, H), (110.5, 69.5), (23.5, 69.5), (23.5, H), (0, H),
           (0, 68.6), (11.5, 68.6), (11.5, 56.0), (0, 56.0)]
poly(t, outline)
for x, y in HOLES:
    circle(t, x, y, 3.2)
for x, y in LED_CH + [LED_12V, LED_3V3]:
    circle(t, x, y, 3.0)
for x, y in PI_HOLES:
    circle(t, x, y, 2.7)
pi = [(PI_X, PI_Y), (PI_X + 85, PI_Y), (PI_X + 85, PI_Y + 56), (PI_X, PI_Y + 56)]
for (x1, y1), (x2, y2) in zip(pi, pi[1:] + pi[:1]):
    line(t, x1, y1, x2, y2, 0.15)
text(t, 'RASPBERRY PI 4   USB >', PI_X + 42.5, 42.0, 1.3, False)
text(t, 'J4', (nx0 + nx1) / 2, nd + 1.8, 1.1)
text(t, 'MECH8', 75.0, 26.0, 3.2)
text(t, '2 A/USCITA  -  3 A TOTALI  -  9-20 V', 75.0, 32.5, 1.3, False)
text(t, 'CN2 > CARDENZA', 40.0, 9.5, 1.3)
text(t, '3V3', LED_3V3[0] + 4.8, LED_3V3[1], 1.1)
text(t, '12V', LED_12V[0] + 5.2, LED_12V[1], 1.1)
text(t, '12V IN', 19.0, 62.0, 1.2)
text(t, '+', 13.6, 64.5, 1.6); text(t, '-', 13.6, 59.5, 1.6)
text(t, 'DC 5.5x2.5', 18.0, 46.0, 1.1, False)
for n, x in enumerate(XC):
    text(t, str(n + 1), x + 1.2, 56.6, 1.4)
    text(t, 'OUT%d' % (n + 1), x, 66.8, 1.0, False)
    text(t, '-', x - 4.0, 66.8, 1.2); text(t, '+', x + 4.0, 66.8, 1.2)
line(t, 25.0, 52.0, 109.0, 52.0)
pcbnew.SaveBoard(os.path.join(HERE, 'panel_top.kicad_pcb'), t)

# ---------------- bottom panel ----------------
bo = new_board()
poly(bo, [(0, 0), (W, 0), (W, H), (0, H)])
for x, y in HOLES:
    circle(bo, x, y, 3.2)
text(bo, 'MECH8 v1.1', W / 2, 30.0, 2.6)
text(bo, 'bottom panel - M3 standoffs: 8 mm below the board, 25 mm above', W / 2, 36.0, 1.1, False)
for x, y in [(12, 12), (W - 12, 12), (12, H - 12), (W - 12, H - 12)]:
    circle(bo, x, y, 10.0, pcbnew.F_SilkS, 0.2)
text(bo, 'feet', 12, 12, 1.0, False)
pcbnew.SaveBoard(os.path.join(HERE, 'panel_bottom.kicad_pcb'), bo)
print('ok')
