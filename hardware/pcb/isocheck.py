import pcbnew, re, sys
b = pcbnew.LoadBoard(sys.argv[1])
OY = 100.0
logic = re.compile(r'^(GND|3V3|VIN5|SCL|SDA|LEDP33|PWM\d|X\d+|OA\d)$')
bad = 0; nl = set(); npw = set()
def side(name): return 'L' if logic.match(name) else 'P'
def ys(item):
    bb = item.GetBoundingBox(); return pcbnew.ToMM(bb.GetTop()) - OY, pcbnew.ToMM(bb.GetBottom()) - OY
for t in b.GetTracks():
    n = t.GetNetname(); s = side(n); (nl if s == 'L' else npw).add(n)
    y0, y1 = ys(t)
    if (s == 'L' and y1 > 37.3) or (s == 'P' and y0 < 38.7):
        bad += 1; print('track/via across:', n, round(y0, 2), round(y1, 2))
for fp in b.GetFootprints():
    for p in fp.Pads():
        n = p.GetNetname()
        if not n: continue
        s = side(n); y0, y1 = ys(p)
        if (s == 'L' and y1 > 37.3) or (s == 'P' and y0 < 38.7):
            bad += 1; print('pad across:', fp.GetReference(), p.GetNumber(), n)
for z in b.Zones():
    n = z.GetNetname(); s = side(n)
    for layer in (pcbnew.F_Cu, pcbnew.B_Cu):
        if not z.IsOnLayer(layer): continue
        bb = z.GetFilledPolysList(layer).BBox()
        y0, y1 = pcbnew.ToMM(bb.GetTop()) - OY, pcbnew.ToMM(bb.GetBottom()) - OY
        if (s == 'L' and y1 > 37.3) or (s == 'P' and y0 < 38.7):
            bad += 1; print('zone across:', n, y0, y1)
print('logic nets:', sorted(nl)); print('power nets:', sorted(npw))
print('VIOLATIONS', bad)
