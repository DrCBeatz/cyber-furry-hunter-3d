#!/usr/bin/env python3
"""Build the full-screen mission briefing using the shared presentation font."""
from pathlib import Path
import json
import re

ROOT = Path(__file__).resolve().parents[1]
ESCAPE_SECONDS = int(re.search(r'^ESCAPE_SECONDS=(\d+)$',
    (ROOT / 'src/encounter.s').read_text(), re.M)[1])
ASSETS = ROOT / 'assets'
font_manifest = json.loads((ASSETS / 'boot-manifest.json').read_text())
font = font_manifest['font']
red_font = font_manifest['colorFont']['red']
title = 'CYBER-FURRY HUNTER 3D'
lines = [
    (2, (32-len(title))//2, title),
    (4, 4, 'MISSION 04  CORE SHUTDOWN'),
    (6, 4, 'RANGED / ARMORED GUARDS'),
    (9, 2, '1) CLEAR BOTH FSI GUARDS'),
    (11, 2, '2) PRESS A AT THE CORE'),
    (13, 2, '3) RETURN TO ENTRY BAY'),
    (15, 5, f'{ESCAPE_SECONDS} SECONDS TO EXTRACT'),
    (16, 5, 'RETURN TO THE E MARKER'),
    (18, 3, 'UP/DOWN'), (18, 12, 'WALK'),
    (19, 3, 'L/R'), (19, 12, 'TURN'),
    (20, 3, 'A + L/R'), (20, 12, 'STRAFE'),
    (21, 3, 'B'), (21, 12, 'HOLD TO FIRE'),

    (23, 3, 'DODGE INCOMING SHOTS'),
    (24, 3, 'START'), (24, 12, 'PAUSE / RESUME'),
    (26, 6, 'SELECT  SYSTEM GUIDE'),
    (27, 8, 'START TO DEPLOY'),
]
red_spans = [dict(row=2, column=(32 - len(title)) // 2, length=len(title))]
red_spans += [dict(row=row, column=2, length=2) for row in (9, 11, 13)]
nametable = bytearray(1024)
occupied = set()
for row, column, text in lines:
    assert 2 <= row <= 27 and 2 <= column and column + len(text) <= 30
    for index, character in enumerate(text):
        offset = row*32 + column + index
        assert offset not in occupied, 'Briefing text fields must not overlap'
        occupied.add(offset)
        is_red = row == 2 or (row in (9, 11, 13) and index < 2)
        nametable[offset] = red_font[character] if is_red else font[character]
(ASSETS / 'briefing-nametable.bin').write_bytes(nametable)
(ASSETS / 'briefing-manifest.json').write_text(json.dumps(dict(
    title='Cyber-Furry Hunter 3D', displayedTitle=title,
    width=256, height=240, screenWidthTiles=32, screenHeightTiles=30,
    font=font, fontSource='boot-chr.bin', layout=lines,
    colorFont=font_manifest['colorFont'], redSpans=red_spans,
    palette=font_manifest['presentationPalette'],
    nametableBytes=len(nametable), presentationBank=1,
    startupRoutes=['natural power-up', 'skipped power-up'],
    deployInput='Release Start after the screen appears, then press Start',
    otherButtons='Fresh Select opens optional System Guide; B returns; Start deploys. Other buttons ignored.',
    worldSimulation=False, nmiDuringSequence=False,
    graphicsRestoration='Both gameplay pattern banks and both nametables before deployment',
), indent=2) + '\n')
print(f'Briefing: {len(lines)} text fields across the full 256x240 screen.')
