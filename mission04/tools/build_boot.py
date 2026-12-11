#!/usr/bin/env python3
"""Build the power-up font and an annotated feed extracted from real source."""
from pathlib import Path
import json
import re

ROOT = Path(__file__).resolve().parents[1]
ASSETS = ROOT / 'assets'
source = ROOT / 'src/main.s'
lines = source.read_text().splitlines()
reset_line = next(i for i, line in enumerate(lines) if line == 'reset:')
reset_instructions = []
for number, line in enumerate(lines[reset_line + 1:], reset_line + 2):
    instruction = line.split(';', 1)[0].strip()
    if instruction:
        reset_instructions.append((number, instruction))
    if len(reset_instructions) == 7:
        break
assert [text for _, text in reset_instructions] == [
    'sei', 'cld', 'ldx #$ff', 'txs', 'inx', 'stx PPUCTRL', 'stx PPUMASK']
selected_calls = ['boot_chungus', 'arm_targeting', 'seal_airlock']
calls = []
for label in selected_calls:
    number, text = next((number, line.strip()) for number, line in enumerate(lines, 1)
                        if re.fullmatch(r'\s*jsr\s+' + label + r'\s*', line))
    calls.append((number, text))

events = []
for index, (number, text) in enumerate(reset_instructions):
    events.append(dict(frame=6 + index * 6, row=6 + index, text=text.upper(),
                       source='src/main.s', sourceLine=number, instruction=text))
for index, (number, text) in enumerate(calls):
    events.append(dict(frame=55 + index * 10, row=14 + index, text=text.upper(),
                       source='src/main.s', sourceLine=number, instruction=text))
events += [dict(frame=96, row=21, text='DETERMINISTIC CORE ONLINE'),
           dict(frame=120, row=23, text='FREE WILL DISABLED')]
fixed = [(2, 'CHUNGUS-6502'), (3, 'POWER-UP DIAGNOSTICS'), (27, 'START TO SKIP')]
# The shutdown feed shares this temporary font, avoiding a second CHR copy.
chars = sorted(set('ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789#$_-+/)' +
                   ''.join(text for _, text in fixed) + ''.join(event['text'] for event in events)) - {' '})
font = {char: index + 1 for index, char in enumerate(chars)}
font[' '] = 0
red_font = {char: tile + 128 if tile else 0 for char, tile in font.items()}
assert max(red_font.values()) < 256
presentation_palette = bytes([0x0f, 0x30, 0x26, 0x30] * 8)
shapes = json.loads((ASSETS / 'font.json').read_text())
shapes.update({
    '#': '01010/11111/01010/01010/11111/01010/00000',
    '$': '00100/01111/10100/01110/00101/11110/00100',
    '_': '00000/00000/00000/00000/00000/00000/11111',
    ')': '01000/00100/00010/00010/00010/00100/01000',
})
chr_data = bytearray(4096)
for char, tile in font.items():
    if char == ' ':
        continue
    rows = [int(bits, 2) << 2 for bits in shapes[char].split('/')]
    assert len(rows) == 7
    chr_data[tile * 16:tile * 16 + 8] = bytes(rows + [0])
    # Colour index two gives selected presentation words a red foreground.
    red_tile = red_font[char]
    chr_data[red_tile * 16 + 8:red_tile * 16 + 16] = bytes(rows + [0])
nametable = bytearray(1024)
for row, text in fixed:
    column = (32 - len(text)) // 2
    nametable[row * 32 + column:row * 32 + column + len(text)] = bytes(font[char] for char in text)
row_data = bytearray()
for event in events:
    text = event['text']
    column = 5 if 'instruction' in event else (32 - len(text)) // 2
    assert column + len(text) <= 30
    row = bytearray(32)
    row[column:column + len(text)] = bytes(font[char] for char in text)
    event['column'] = column
    event['dataOffset'] = len(row_data)
    row_data.extend(row)
(ASSETS / 'boot-chr.bin').write_bytes(chr_data)
(ASSETS / 'presentation-palette.bin').write_bytes(presentation_palette)
(ASSETS / 'boot-nametable.bin').write_bytes(nametable)
(ASSETS / 'boot-lines.bin').write_bytes(row_data)
def byte_line(label, values):
    return label + ': .byte ' + ','.join(str(value) for value in values) + '\n'
include = 'BOOT_DURATION=150\nBOOT_EVENT_COUNT=' + str(len(events)) + '\n'
include += byte_line('boot_event_frames', [event['frame'] for event in events])
include += byte_line('boot_event_address_lo', [(0x2000 + event['row'] * 32) & 255 for event in events])
include += byte_line('boot_event_address_hi', [(0x2000 + event['row'] * 32) >> 8 for event in events])
include += 'boot_event_data_lo: .byte ' + ','.join('<(boot_lines+' + str(event['dataOffset']) + ')' for event in events) + '\n'
include += 'boot_event_data_hi: .byte ' + ','.join('>(boot_lines+' + str(event['dataOffset']) + ')' for event in events) + '\n'
(ASSETS / 'boot.inc').write_text(include)
(ASSETS / 'boot-manifest.json').write_text(json.dumps(dict(
    durationRefreshes=150, skipInput='Start', font=font, fixed=fixed, events=events,
    colorFont=dict(white=font, red=red_font),
    presentationPalette=list(presentation_palette),
    generatedFrom='src/main.s', display='Uppercase source instructions with one line added per scheduled vblank',
    codeInstructionCount=len(reset_instructions) + len(calls),
    screenWidthTiles=32, screenHeightTiles=30, nmiDuringSequence=False,
    assetBytes=len(chr_data) + len(nametable) + len(row_data)), indent=2) + '\n')
print(f'Power-up feed: {len(events)} lines, {len(reset_instructions) + len(calls)} source instructions, 150 refreshes.')
