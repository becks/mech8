# MECH8 v1.1 circuit

The board has no schematic file: `hardware/pcb/build.py` defines every part and net. This page is
that netlist drawn by hand. Reference designators match the BOM and the silkscreen.

## Logic side

```
J3 VIN5 ──┬── U2 ME6211C33 (3.3 V LDO) ──┬── 3V3
          C3 1 µF                         C4 1 µF, C5 100 nF, C6 10 µF
          │                               R3 1 kΩ + D2 (3V3 LED)
J3 SCL ── U1 PCA9685 SCL      U1 A0–A5, OE, EXTCLK → GND  (address 0x40, outputs enabled)
J3 SDA ── U1 PCA9685 SDA      R4 / R5 (I²C pull-ups) not fitted
U1 LED0–LED7  → PWM1–PWM8 (the eight channels below)
U1 LED8–LED15 → J5 (not fitted)
```

## One output channel (n = 1…8)

```
          logic side                │            load side (isolated)
                                    │
PWMn ── R4n 470 Ω ──► U1n LED ──┐   │   V12 ── R5n 4.7 kΩ ──┐
                                │   │                       │ C
                    GND ◄───────┘   │            U1n EL357N transistor
                                    │                       │ E
                                    │             R1n 100 Ω │
                                    │        Gn ◄───────────┘
                                    │        │
                                    │        ├── R2n 4.7 kΩ ── PGND
                                    │        │
                                    │      Q1n AO3400A  gate
                                    │        drain ── OUTn (J1n −) ──┬── D1n SS34 ──► V12
                                    │        source ── PGND          │   (flyback)
                                    │                                └── D2n LED + R3n 4.7 kΩ ── V12
                                    │
                                    │   J1n +  ── V12 (always on)
```

(`U1n` = U11…U18, `R4n` = R41…R48, and so on.)

When PCA9685 output n is high, the optocoupler's LED is on and its transistor pulls the MOSFET's
gate up from V12 through R5n; R5n and R2n divide it to about half the load supply (≈ 6 V at 12 V,
≈ 10 V at 20 V, inside the AO3400A's ±12 V gate rating). With the output low, R2n holds the gate at
ground: a board without logic power, or a PCA9685 at reset, keeps every output off.

The optocouplers are slow (tens of µs), which limits useful PWM to about 200 Hz.

## Load supply

```
J1 (5.5 × 2.5 jack, centre +) ─┐
J2 (screw terminal)           ─┴── VIN_RAW ── Q1 AO4407A (P-MOSFET, reverse-polarity protection)
                                   gate via R1 10 kΩ to PGND
                               ── V12P ── F1 PTC 3 A ── V12 ──┬── C1 1000 µF 35 V
                                                             ├── C2 100 nF
                                                             └── R2 4.7 kΩ + D1 (12V LED)
```

The logic ground (GND) and the load ground (PGND) are separate; only the optocouplers cross
the isolation gap (`isocheck.py` checks that no copper does).
