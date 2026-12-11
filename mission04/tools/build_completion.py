#!/usr/bin/env python3
"""Build the source-derived node shutdown feed and mission result rows."""
from pathlib import Path
import json

ROOT = Path(__file__).resolve().parents[1]
ASSETS = ROOT / 'assets'
source = ROOT / 'src/encounter.s'
instructions = [(number, line.split(';', 1)[0].strip())
                for number, line in enumerate(source.read_text().splitlines(), 1)]
start = next(index for index, (_, text) in enumerate(instructions)
             if text == 'halt_fsi_node:')
selected = [(number, text) for number, text in instructions[start + 1:] if text][:4]
assert [text for _, text in selected] == [
    'lda #2', 'sta encounter_state', 'lda #OBJECTIVE_COMPLETE', 'sta encounter_objective']

events = []
for (number, instruction), frame, row in zip(selected, [6, 18, 30, 42], range(7, 11)):
    events.append(dict(frame=frame, row=row, text=instruction.upper(),
                       source='src/encounter.s', sourceLine=number, instruction=instruction))
events += [dict(frame=60, row=13, text='FSI CORE OFFLINE'),
           dict(frame=78, row=16, text='EXTRACTION COMPLETE'),
           dict(frame=84, row=19, text='CORE DISABLED'.ljust(16) + '0/1', stat='ram'),
           dict(frame=90, row=20, text='GUARDS CLEARED'.ljust(16) + '0/2', stat='guards'),
           dict(frame=96, row=22, text='INTEGRITY'.ljust(16) + '0/3', stat='health'),
           dict(frame=102, row=23, text='REPAIRS USED'.ljust(16) + '0/1', stat='repairs'),
           dict(frame=114, row=27, text='START FOR FINAL REPORT')]
fixed = [(2, 'MISSION 04'), (3, 'CORE SHUTDOWN')]
font_manifest = json.loads((ASSETS / 'boot-manifest.json').read_text())
font = font_manifest['font']
red_font = font_manifest['colorFont']['red']
stats = ['ram', 'guards', 'health', 'repairs']
row_data = bytearray()
for row, text in fixed:
    column = (32 - len(text)) // 2
    encoded = bytearray(32)
    encoded[column:column + len(text)] = bytes(red_font[character] for character in text)
    row_data.extend(encoded)
for event in events:
    text = event['text']
    if 'instruction' in event:
        column = 4
    elif 'stat' in event:
        column = 6
    else:
        column = (32 - len(text)) // 2
    assert 2 <= column and column + len(text) <= 30
    encoded = bytearray(32)
    event['color'] = 'red' if event['row'] == 16 else 'white'
    event_font = font_manifest['colorFont'][event['color']]
    encoded[column:column + len(text)] = bytes(event_font[character] for character in text)
    event['column'] = column
    event['dataOffset'] = len(row_data)
    if 'stat' in event:
        event['digitColumn'] = column + text.index('0/')
    row_data.extend(encoded)
(ASSETS / 'completion-lines.bin').write_bytes(row_data)


def byte_line(label, values):
    return label + ': .byte ' + ','.join(str(value) for value in values) + '\n'


include = 'COMPLETION_DURATION=114\nCOMPLETION_EVENT_COUNT=' + str(len(events)) + '\n'
include += byte_line('completion_event_frames', [event['frame'] for event in events])
include += byte_line('completion_event_address_lo', [(0x2000 + event['row'] * 32) & 255 for event in events])
include += byte_line('completion_event_address_hi', [(0x2000 + event['row'] * 32) >> 8 for event in events])
include += 'completion_event_data_lo: .byte ' + ','.join('<(completion_lines+' + str(event['dataOffset']) + ')' for event in events) + '\n'
include += 'completion_event_data_hi: .byte ' + ','.join('>(completion_lines+' + str(event['dataOffset']) + ')' for event in events) + '\n'
include += byte_line('completion_event_stat', [stats.index(event['stat']) if 'stat' in event else 255 for event in events])
include += byte_line('completion_event_digit_column', [event.get('digitColumn', 255) for event in events])
include += byte_line('completion_digits', [font[str(value)] for value in range(10)])
(ASSETS / 'completion.inc').write_text(include)
(ASSETS / 'completion-manifest.json').write_text(json.dumps(dict(
    title='Cyber-Furry Hunter 3D mission complete', durationRefreshes=114,
    font=font, sharedFont='boot-chr.bin', fixed=fixed, fixedBytes=64, events=events,
    colorFont=font_manifest['colorFont'], fixedColor='red',
    palette=font_manifest['presentationPalette'],
    generatedFrom='src/encounter.s', sourceRoutine='halt_fsi_node',
    codeInstructionCount=len(selected), screenWidthTiles=32, screenHeightTiles=30,
    nmiDuringSequence=False, maximumVisibleTransferBytes=32,
    restartInput='Release Start after the prompt, then press Start for the campaign ending',
    stats={name: {'source': symbol, 'snapshot': 'completion_' + name}
           for name, symbol in zip(stats, ['module_count', 'kill_count', 'player_hp', 'pickup_count'])},
    sound=dict(channel='triangle', durationRefreshes=36, startPeriod=96,
               periodStep=24, linearActive=255, linearSilent=128),
    assetBytes=len(row_data), nametable='Cleared at runtime, then populated with fixed and scheduled rows',
), indent=2) + '\n')
print(f'Completion feed: {len(events)} lines, {len(selected)} source instructions, prompt at114 refreshes.')
