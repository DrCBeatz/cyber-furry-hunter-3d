# Cyber-Furry Hunter 3d

A short, four-mission first-person shooter for the Nintendo Entertainment
System. Explore a hostile data centre, recover stolen computer components,
fight its cyborg guards, and escape after shutting down the FSI core.

You play Chungus-6502: humanity's last hope, running on decidedly limited
hardware. The game uses monochrome vector graphics, a rechargeable railgun,
and a terminal-style interface built around real 6502 assembly instructions.

## Play

[Download the current NTSC ROM](release/cyber-furry-hunter-3d-ntsc.nes).
It includes all four missions, sound effects, the animated System Guide and
the Chungus-6502 ending reveal. Original music is planned; this snapshot has
sound effects only.

Use an NES emulator with MMC1 and cartridge RAM support. The current ROM has
been checked in Mesen and the project's corrected JSNES configuration at
normal NTSC speed. The cartridge layout is 256 KiB PRG ROM, 8 KiB CHR RAM and
8 KiB PRG RAM, with no expansion processor. Physical-console testing has not
yet been recorded. See [build and compatibility notes](docs/BUILDING.md).

| NES input | Action |
| --- | --- |
| Up / Down | Walk forward / backward |
| Left / Right | Turn |
| A + Left / Right | Strafe |
| B, held or pressed | Fire when the railgun is charged |
| A | Use a nearby mission node |
| Start | Pause / resume during a mission |
| Select | Toggle opaque / transparent server-rack cover rendering |

The cover-view toggle changes visibility, not collision or protection. Leaving
the rack transparent can improve rendering speed in demanding views.

On a briefing screen, **Select** opens the System Guide. Use **Left / Right**
to change pages, **B** to return, or **Start** to deploy. On mission results and
retry screens, press **Start** after the prompt appears.

## Build

Install Python 3 and the cc65 toolchain, with `ca65` and `ld65` on your `PATH`:

```sh
python3 tools/build.py
```

The output is `release/cyber-furry-hunter-3d-ntsc.nes`. All required inputs are
in this repository. No other game ROM, previous build, image-generation tool
or surrounding research workspace is required. See [BUILDING.md](docs/BUILDING.md)
for validation and source-layout details.

## Development

The renderer projects three-dimensional line geometry and clips it against
opaque walls, doors and cover. Levels combine angled walls, floor steps,
room visibility limits and automatic doors. Gameplay includes melee, ranged
and armoured guards, repair and Overdrive pickups, a keycard, and a timed escape.

This repository contains one current source snapshot and one current ROM.
Generated assets, emulator logs and historical experiments are excluded.
The implementation was developed with AI assistance; see [credits](CREDITS.md).

## License and assets

The original program code and build/test tools are licensed under the
[MIT License](LICENSE). The ending portrait is based on a Big Chungus reference;
the code license does not grant rights to that underlying character or reference
art. See [asset provenance and scope](docs/ASSETS.md).
