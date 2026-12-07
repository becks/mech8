# v1.1: route the logic nets inside the logic side only, then pour GND (logic) and PGND (12 V) apart.
import pcbnew, os, subprocess, sys
HERE = os.path.dirname(os.path.abspath(__file__))
OX, OY, W, H = 100.0, 100.0, 118.0, 82.0
Y_LOGIC, Y_POWER = 37.3, 38.7
b = pcbnew.LoadBoard(os.path.join(HERE, 'mech8_unrouted.kicad_pcb'))
ds = b.GetDesignSettings()
ds.m_TrackMinWidth = pcbnew.FromMM(0.15); ds.m_MinClearance = pcbnew.FromMM(0.15)
def P(x, y): return pcbnew.VECTOR2I(pcbnew.FromMM(OX + x), pcbnew.FromMM(OY + y))
def poly(z, pts):
    o = z.Outline(); o.NewOutline()
    for x, y in pts: o.Append(pcbnew.FromMM(OX + x), pcbnew.FromMM(OY + y))
grounds = []
for fp in b.GetFootprints():
    for p in fp.Pads():
        if p.GetNetname() in ('GND', 'PGND'):
            grounds.append((p, p.GetNetname())); p.SetNetCode(0)
# keep the router out of the 12 V side (everything there is hand-routed)
ko = pcbnew.ZONE(b)
ko.SetIsRuleArea(True); ko.SetDoNotAllowTracks(True); ko.SetDoNotAllowVias(True); ko.SetDoNotAllowZoneFills(True)
ko.SetDoNotAllowPads(False); ko.SetDoNotAllowFootprints(False)
ls = pcbnew.LSET(); ls.AddLayer(pcbnew.F_Cu); ls.AddLayer(pcbnew.B_Cu); ko.SetLayerSet(ls)
poly(ko, [(0, Y_LOGIC), (W, Y_LOGIC), (W, H), (0, H)])
b.Add(ko)
dsn, ses = os.path.join(HERE, 'mech8.dsn'), os.path.join(HERE, 'mech8.ses')
assert pcbnew.ExportSpecctraDSN(b, dsn)
if os.path.exists(ses): os.remove(ses)
r = subprocess.run(['/opt/homebrew/opt/openjdk/bin/java', '-jar', os.path.join(HERE, 'freerouting.jar'), '-de', dsn, '-do', ses,
                    '-mp', '40', '--gui.enabled=false'], capture_output=True, text=True, timeout=900)
print('\n'.join(l for l in r.stdout.splitlines() if 'unrouted' in l or 'completed' in l)[-2500:])
assert os.path.exists(ses), r.stderr[-2000:]
assert pcbnew.ImportSpecctraSES(b, ses)
b.Remove(ko)
for p, n in grounds: p.SetNet(b.FindNet(n))
for t in b.GetTracks():
    if t.Type() == pcbnew.PCB_TRACE_T and t.GetWidth() < pcbnew.FromMM(0.15): t.SetWidth(pcbnew.FromMM(0.15))
for netname, (y0, y1) in (('GND', (0.3, Y_LOGIC)), ('PGND', (Y_POWER, H - 0.3))):
    for layer in (pcbnew.F_Cu, pcbnew.B_Cu):
        z = pcbnew.ZONE(b); z.SetLayer(layer); z.SetNet(b.FindNet(netname))
        poly(z, [(0.3, y0), (W - 0.3, y0), (W - 0.3, y1), (0.3, y1)])
        z.SetLocalClearance(pcbnew.FromMM(0.3)); z.SetMinThickness(pcbnew.FromMM(0.25))
        z.SetPadConnection(pcbnew.ZONE_CONNECTION_THT_THERMAL)
        z.SetThermalReliefGap(pcbnew.FromMM(0.4)); z.SetThermalReliefSpokeWidth(pcbnew.FromMM(0.5))
        z.SetIslandRemovalMode(pcbnew.ISLAND_REMOVAL_MODE_ALWAYS)
        b.Add(z)
pcbnew.ZONE_FILLER(b).Fill(b.Zones())
pcbnew.SaveBoard(os.path.join(HERE, 'mech8.kicad_pcb'), b)
print('saved')
