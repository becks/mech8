# MECH8

An 8-channel, opto-isolated, I²C-controlled low-side MOSFET driver for 9–20 V loads:
solenoids, small DC motors, vibration motors, electromagnets, lamps and LED strips.
It is made for musical and kinetic experiments: a groovebox, a norns or a Raspberry Pi
plays objects through it.

![MECH8 v1.1](docs/render.png)

> **Experimental hardware.** Two v1.1 boards have been built and run with LEDs, two 12 V
> lock solenoids and the software in this repository. The design has **not** been reviewed
> by an electronics engineer. Build and use it at your own risk; read the safety notes below.

## Examples

MECH8 on Instagram:

- [Euclidean rhythms with solenoids, a kalimba and Wingie2](https://www.instagram.com/p/Dhf2allgNog/)
- [Mechanical kalimba](https://www.instagram.com/p/Dg4prTVgIUV/)
- [The MECH8 board](https://www.instagram.com/p/Dgj7PM1AFYE/)

## Specifications

| | |
|---|---|
| Controller | NXP PCA9685 (16-channel, 12-bit PWM), I²C address **0x40** (A0–A5 tied low) |
| Outputs | 8 × low-side N-MOSFET (AO3400A), each with a flyback Schottky (SS34) and an LED |
| Isolation | one optocoupler per channel (EL357N): logic and power sides share no ground |
| Load supply | 9–20 V DC, 5.5 × 2.5 mm jack (centre positive) or screw terminal |
| Protection | reverse-polarity P-MOSFET (AO4407A), 3 A resettable fuse (PTC) on the load supply |
| Current | about 2 A per output for short pulses, **3 A in total** (fuse) |
| PWM | about 200 Hz is the useful limit through the optocouplers (one frequency for all channels) |
| Logic supply | 3.3–5.5 V on VIN5 → on-board 3.3 V regulator (ME6211) |
| Size | 118 × 82 mm, four M3 holes |

The circuit is described channel by channel in [docs/circuit.md](docs/circuit.md).

## Connectors

**J3: I²C in, JST SH 1.0 mm, 4 pins**

| pin | 1 | 2 | 3 | 4 |
|---|---|---|---|---|
| signal | SCL | SDA | VIN5 (3.3–5.5 V) | GND |

> J3's pin order is **not** the Qwiic / STEMMA QT order (GND, 3V3, SDA, SCL). Never plug it
> into a Qwiic port with a straight cable. Check every wire with a meter before the first power-up.

J3 has the same order as the AUX port (CN2) of the 203 Systems Cardenza, so a straight JST SH
4-pin cable connects the two.

**J4: I²C test header (not fitted), 2.54 mm**: 1 GND, 2 3V3, 3 SDA, 4 SCL. Use J3 *or* J4, never both.

**J5: PCA9685 channels 9–16 (not fitted), 2.54 mm**: 3.3 V PWM signals (no driver stage),
plus 3V3 and GND. Usable for servos (with their own 5 V supply) or external MOSFET modules.

**J11–J18: OUT1–OUT8**: the **+** terminal is always at the load supply; the **−** terminal is
switched to ground. Connect the load between them.

There are **no I²C pull-up resistors** on the board (R4/R5 are not fitted): the host provides
them (a Raspberry Pi has 1.8 kΩ on its I²C pins).

### Wiring to a Raspberry Pi

| J3 pin | signal | Pi header pin |
|---|---|---|
| 1 | SCL | 5 (GPIO3) |
| 2 | SDA | 3 (GPIO2) |
| 3 | VIN5 | 2 (5 V) |
| 4 | GND | 6 (GND) |

Enable I²C (`dtparam=i2c_arm=on` in `config.txt`), then `i2cdetect -y 1` must show `40`
(and `70`, the PCA9685's all-call address).

## First power-up

1. With nothing plugged in, check the cable with a meter: GND to GND, and no short between any two wires.
2. Connect the logic side only (no load supply). The 3V3 LED lights; the board answers at 0x40.
3. Connect the load supply with **no loads** on the outputs. The 12V LED lights; turn each output
   on from software and watch its LED.
4. Add one load at a time.

## Safety notes

- **Solenoids heat up.** Lock and push-pull solenoids are made for short pulses. Drive them with
  pulses (5–20 ms is plenty for a strike), never hold them on unless the part is rated for it.
  `mechd` caps pulse and hold times.
- Watch the **3 A total**: count every load that can be on at the same time.
- Low-voltage motors (3 V, 5 V) need a series resistor or a capped PWM level, or they burn.
- This board switches **DC only**. Never connect mains voltage to it.

## Software

`software/norns/` drives the board from a Raspberry Pi running [norns](https://monome.org/docs/norns/)
(it also works on a plain Pi; only the scripts need norns):

- **`mechd.py`**: a small daemon that owns the board and listens for OSC on UDP 9000.
  Each output has a mode: `pulse` (a note fires a pulse of `pulse_min`–`pulse_max` ms by velocity),
  `hold` (on until note-off, `hold_max` at most) or `lamp` (PWM level).
  Commands: `/mech/note out vel`, `/mech/cc out val`, `/mech/level out 0..1`, `/mech/pulse out ms`,
  `/mech/off`, `/mech/reload`, `/mech/ping`. Everything is switched off at start, at exit, and when
  the pings from norns stop. Settings: `~/dust/data/mech/mech.cfg`.
- **`mech/`**: a norns mod. MIDI notes from any device (channel and first note configurable) play
  OUT1–OUT8, CC 1–8 set lamp levels; the settings live in SYSTEM > MODS > MECH.
- **Scripts**: `mechtest` (test every output), `euclide` (eight Euclidean rhythms on eight outputs),
  `euclide_duo` (two rhythms on two solenoids), `tocco` (two asynchronous loopers of solenoid strikes),
  `pioggia` (rain falling on eight lights). Their SuperCollider engine `Gocce` lives in
  `pioggia/lib/`: install `pioggia` for any of the sound-making scripts.

Install on the Pi:

```sh
pip3 install smbus2
cp software/norns/mechd.py ~/mechd.py
sudo cp software/norns/mechd.service /etc/systemd/system/
sudo systemctl enable --now mechd
cp -r software/norns/mech ~/dust/code/          # then enable it in SYSTEM > MODS and restart
cp -r software/norns/{mechtest,euclide,euclide_duo,tocco,pioggia} ~/dust/code/
```

## Making it

`hardware/pcb/fab/` has everything JLCPCB needs for a 2-layer, 1.6 mm board with assembly:

- `mech8-gerber-jlcpcb.zip`: Gerber and drill files;
- `BOM-jlcpcb.csv` and `CPL-jlcpcb.csv`: parts (with LCSC numbers) and their placement.

Other fabs work too; the BOM lists every part by value and footprint.

The board was generated from Python with KiCad's `pcbnew` module (KiCad 10): `build.py` places the
parts and draws the fixed tracks, `route.py` routes the rest with [Freerouting](https://github.com/freerouting/freerouting)
(not included: put `freerouting.jar` beside it), `isocheck.py` checks that no copper crosses the isolation
gap. `mech8.kicad_pcb` is the routed board the Gerbers come from; open it in KiCad to inspect or change it.
The 3D models of the LCSC parts are not included; download them from LCSC / EasyEDA if you want the 3D view.

Optional enclosure:

- `hardware/panels/`: top and bottom panels, as copper-less PCBs (`fab/panel_*-jlcpcb.zip`) or as DXF
  for laser-cut acrylic (`laser/`). The top panel has room for a Raspberry Pi 4 above the board.
- `hardware/print/`: 3D-printed bases (STL), for the board alone or with a Pi 4, for self-tapping screws
  (`autofilettanti`) or heat-set inserts (`inserti`).

## Licence

- Hardware (`hardware/`): [CERN-OHL-S-2.0](hardware/LICENSE). Source location: https://github.com/becks/mech8
- Software (`software/`): [GPL-3.0](software/LICENSE).

Cardenza is a product of 203 Systems. MECH8 is an independent project and is not affiliated with
or endorsed by 203 Systems.
