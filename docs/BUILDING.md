# Building and testing

## Requirements

- Python 3.10 or newer; the build uses only its standard library.
- The cc65 toolchain: `ca65` and `ld65` available on `PATH`.
- Node.js 20 or newer and npm for optional automated emulator tests.

The accepted build was reproduced with Python 3.13.5 and ca65/ld65 V2.18.
Python packages, commercial ROMs and external game-source directories are not
required. Build and test from the repository root.

```sh
python3 tools/build.py
```

The builder generates mission graphics, mathematical lookup tables and menu
assets; assembles four missions; links the shared presentation service; and
packs the MMC1 cartridge. It checks bank limits, RAM boundaries, overlay
placement and shared metadata before writing the ROM and release manifest.

`release/SHA256SUMS` records the ROM checksum. The initial accepted snapshot is:

```text
aeee6d133aa301de059d15f7b30182b2af3a5ec1775c865cb3ed9420525a0177
```

Source changes will normally produce a different checksum. Generated files
under `build/`, mission `assets/`, presentation output and `verification/`
are ignored by Git. Keep each mission's committed `assets/font.json` and all
of `presentation/reveal-source/`; those are source inputs, not disposable output.

## Automated checks

After building:

```sh
npm ci
npm test
npm run test:campaign
```

The tests install a pinned JSNES development dependency and use a local MMC1
compatibility correction. They exercise the actual release ROM. Generated
reports and captures stay in `verification/` and are not committed.

The test commands and any native-emulator options are declared in `package.json`.
The full campaign run takes longer than the focused guide, bank, spark and
ending checks. A test that uses a controlled state fixture states that limitation
in its report; it is not presented as a controller-only full playthrough.

Optional native checks require a Mesen executable with Lua scripting support.
Set `MESEN_BIN` to its path, or put `Mesen` on your `PATH`:

```sh
MESEN_BIN=/path/to/Mesen npm run test:native:guide
MESEN_BIN=/path/to/Mesen npm run test:native:reveal
```

## Source layout

| Directory | Purpose |
| --- | --- |
| `src/` | Campaign bank switching and shared rendering/feedback includes |
| `mission01/` … `mission04/` | Mission assembly, geometry/UI generators and source font |
| `presentation/` | Startup, briefing, guide, results, shutdown and ending code |
| `presentation/reveal-source/` | Native NES portrait graphics and visor-animation inputs |
| `tools/` | Complete cartridge build and presentation asset generators |
| `tests/` | Portable emulator regression checks |
| `release/` | One current playable ROM, checksum and build/memory manifest |

Mission geometry and item/enemy art are generated from each mission's
`tools/build_scene.py`; gameplay constants live in its `src/` directory.
`tools/build_guide.py` generates the 16-pose item rotation. Presentation text
comes from mission UI generators and the shared presentation generators.

## Emulator and hardware notes

Select NTSC timing and keep normal CPU/PPU timing. MMC1 support is required;
an emulator's ability to load NROM games alone is not sufficient. The tested
browser configuration includes a local correction for MMC1 32 KiB bank
selection; see the test compatibility module and its comments.

Mesen checks of the accepted guide build confirmed that animation writes stay
inside vblank and each pose lasts eight refreshes. No physical NES compatibility
test is claimed by this repository. The game does not require overclocking or
an expansion CPU.
