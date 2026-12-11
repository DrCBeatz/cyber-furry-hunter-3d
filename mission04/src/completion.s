; Completed mission presentation runs in bank1 after gameplay is disarmed.
; Shared font, sparse rows and a cleared nametable keep this screen bounded.
.setcpu "6502"
.import boot_load_chr,presentation_unpack,boot_clear_runtime,boot_finish,boot_wait_vblank,read_pad
.import presentation_palette,module_count,kill_count,player_hp,pickup_count
.import campaign_continue
.export completion_run,completion_begin,completion_finish,completion_audio
.export completion_tick,completion_event,completion_pad,completion_previous_pad
.export completion_sound_ticks,completion_period,completion_ready
.export completion_ram,completion_guards,completion_health,completion_repairs
.export completion_lines

PPUCTRL=$2000
PPUMASK=$2001
PPUSTATUS=$2002
PPUSCROLL=$2005
PPUADDR=$2006
PPUDATA=$2007

; Runtime is stopped. Snapshot counters before these aliases replace its
; zero-page workspace. Reboot clears every alias before the next mission.
completion_tick=$00
completion_event=$01
completion_pad=$02
completion_pointer=$03
completion_previous_pad=$05
completion_sound_ticks=$06
completion_period=$07
completion_ready=$09
completion_ram=$0b
completion_guards=$0c
completion_health=$0d
completion_repairs=$0e
completion_stat_tile=$0f

.segment "BOOTDATA"
.include "../assets/completion.inc"
completion_lines: .incbin "../assets/completion-lines.bin"

.proc completion_run
    lda module_count
    sta completion_ram
    lda kill_count
    sta completion_guards
    lda player_hp
    sta completion_health
    lda pickup_count
    sta completion_repairs
    lda #0
    sta completion_tick
    sta completion_event
    sta completion_ready
    sta PPUCTRL
    sta PPUMASK
    sta $4015
    bit PPUSTATUS
    sta PPUADDR
    sta PPUADDR
    jsr boot_load_chr
    lda #$3f
    sta PPUADDR
    lda #0
    sta PPUADDR
@palette:
    lda presentation_palette,x
    sta PPUDATA
    inx
    cpx #32
    bne @palette
    lda #$20
    sta PPUADDR
    lda #0
    sta PPUADDR
    ldx #4
    ldy #0
@clear:
    sta PPUDATA
    iny
    bne @clear
    dex
    bne @clear
    lda #$20
    sta PPUADDR
    lda #$40
    sta PPUADDR
    ldx #0
@fixed:
    lda completion_lines,x
    sta PPUDATA
    inx
    cpx #64
    bne @fixed
    lda #$10
    sta completion_previous_pad
    lda #36
    sta completion_sound_ticks
    lda #96
    sta completion_period
    lda #0
    sta completion_period+1
    jsr boot_wait_vblank
    bit PPUSTATUS
    lda #0
    sta PPUSCROLL
    sta PPUSCROLL
    sta PPUCTRL
    lda #$0e
    sta PPUMASK
    lda #$04
    sta $4015
    jsr completion_audio
.endproc

completion_begin:
    jsr boot_wait_vblank
    lda completion_tick
    cmp #COMPLETION_DURATION
    bcs @scroll
    inc completion_tick
    ldx completion_event
    cpx #COMPLETION_EVENT_COUNT
    bcs @scroll
    lda completion_tick
    cmp completion_event_frames,x
    bne @scroll
    lda completion_event_data_lo,x
    sta completion_pointer
    lda completion_event_data_hi,x
    sta completion_pointer+1
    lda completion_event_stat,x
    bmi @address
    tay
    lda completion_ram,y
    tay
    lda completion_digits,y
    sta completion_stat_tile
@address:
    lda completion_event_address_hi,x
    sta PPUADDR
    lda completion_event_address_lo,x
    sta PPUADDR
    ldy #0
@row:
    tya
    cmp completion_event_digit_column,x
    bne @literal
    lda completion_stat_tile
    jmp @write
@literal:
    lda (completion_pointer),y
@write:
    sta PPUDATA
    iny
    cpy #32
    bne @row
    inc completion_event
@scroll:
    bit PPUSTATUS
    lda #0
    sta PPUSCROLL
    sta PPUSCROLL
    sta PPUCTRL
    jsr completion_audio
    jsr read_pad
    and #$10
    tax
    lda completion_ready
    bne @input
    lda completion_tick
    cmp #COMPLETION_DURATION
    bcc @next
    lda #1
    sta completion_ready
    jmp completion_begin
@input:
    txa
    beq @released
    lda completion_previous_pad
    beq completion_finish
@released:
    stx completion_previous_pad
@next:
    jmp completion_begin

completion_finish:
    lda #0
    sta PPUMASK
    sta $4015
    jmp campaign_continue

; Preserve the original node's 36-refresh triangle power-down. The first
; period is96; each following active refresh increases it by24, lowering pitch.
.proc completion_audio
    lda completion_sound_ticks
    beq silent
    cmp #36
    beq emit
    clc
    lda completion_period
    adc #24
    sta completion_period
    bcc emit
    inc completion_period+1
emit:
    lda #$ff
    sta $4008
    lda completion_period
    sta $400a
    lda completion_period+1
    sta $400b
    dec completion_sound_ticks
    rts
silent:
    lda #$80
    sta $4008
    rts
.endproc
