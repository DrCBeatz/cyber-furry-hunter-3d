#!/usr/bin/env python3
"""Generate a defeat-code feed using the shared power-up font."""
from pathlib import Path
import json

ROOT = Path(__file__).resolve().parents[1]
ASSETS = ROOT / 'assets'
source = ROOT / 'src/encounter.s'
lines = source.read_text().splitlines()
instructions = [(number, line.split(';', 1)[0].strip())
                for number, line in enumerate(lines, 1)]
health_line = next(index for index, (_, text) in enumerate(instructions)
                   if text == 'lda player_hp')
shutdown_line = next(index for index, (_, text) in enumerate(instructions)
                     if text == 'system_shutdown:')
selected = instructions[health_line:health_line + 2]
selected += instructions[shutdown_line + 1:shutdown_line + 5]
assert [text for _, text in selected] == [
    'lda player_hp', 'jeq system_shutdown', 'lda #3', 'sta encounter_state',
    'lda #OBJECTIVE_DEFEATED', 'sta encounter_objective']

events = []
for (number, instruction), frame, row in zip(
        selected, [6, 14, 28, 36, 44, 52], [7, 8, 10, 11, 12, 13]):
    events.append(dict(frame=frame, row=row, text=instruction.upper(),
                       source='src/encounter.s', sourceLine=number,
                       instruction=instruction))
events += [dict(frame=72, row=17, text='CORE INTEGRITY LOST'),
           dict(frame=100, row=20, text='CHUNGUS-6502 OFFLINE'),
           dict(frame=126, row=23, text='WARRANTY VOID'),
           dict(frame=150, row=27, text='START TO REBOOT')]
fixed = [(2, 'CHUNGUS-6502'), (3, 'SHUTDOWN DIAGNOSTICS')]
font = json.loads((ASSETS / 'boot-manifest.json').read_text())['font']
nametable = bytearray(1024)
for row, text in fixed:
    column = (32 - len(text)) // 2
    nametable[row * 32 + column:row * 32 + column + len(text)] = bytes(font[ch] for ch in text)

row_data = bytearray()
for event in events:
    text = event['text']
    column = 4 if 'instruction' in event else (32 - len(text)) // 2
    assert column >= 2 and column + len(text) <= 30
    row = bytearray(32)
    row[column:column + len(text)] = bytes(font[ch] for ch in text)
    event['column'] = column
    event['dataOffset'] = len(row_data)
    row_data.extend(row)
(ASSETS / 'shutdown-nametable.bin').write_bytes(nametable)
(ASSETS / 'shutdown-lines.bin').write_bytes(row_data)

def byte_line(label, values):
    return label + ': .byte ' + ','.join(str(value) for value in values) + '\n'

include = 'SHUTDOWN_DURATION=150\nSHUTDOWN_EVENT_COUNT=' + str(len(events)) + '\n'
include += byte_line('shutdown_event_frames', [event['frame'] for event in events])
include += byte_line('shutdown_event_address_lo', [(0x2000 + event['row'] * 32) & 255 for event in events])
include += byte_line('shutdown_event_address_hi', [(0x2000 + event['row'] * 32) >> 8 for event in events])
include += 'shutdown_event_data_lo: .byte ' + ','.join('<(shutdown_lines+' + str(event['dataOffset']) + ')' for event in events) + '\n'
include += 'shutdown_event_data_hi: .byte ' + ','.join('>(shutdown_lines+' + str(event['dataOffset']) + ')' for event in events) + '\n'
(ASSETS / 'shutdown.inc').write_text(include)
(ASSETS / 'shutdown-manifest.json').write_text(json.dumps(dict(
    durationRefreshes=150, waitForReboot=True, rebootInput='Fresh Start after prompt and release',
    font=font, sharedFont='boot-chr.bin', fixed=fixed, events=events,
    generatedFrom='src/encounter.s', codeInstructionCount=len(selected),
    screenWidthTiles=32, screenHeightTiles=30, nmiDuringSequence=False,
    sound=dict(channel='pulse2', durationRefreshes=48, startPeriod=192,
               periodStep=24, initialVolume=12, finalVolume=1),
    assetBytes=len(nametable) + len(row_data)), indent=2) + '\n')
print(f'Shutdown feed: {len(events)} lines, {len(selected)} source instructions, prompt at150 refreshes.')
