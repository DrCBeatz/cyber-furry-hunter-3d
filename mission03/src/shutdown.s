; Fatal-player presentation runs in bank1 with gameplay interrupts disabled.
; It shares the power-up font and returns through the normal runtime setup.
.setcpu "6502"
.import boot_load_chr,presentation_unpack,boot_clear_runtime,boot_finish,boot_wait_vblank,read_pad
.import initial_palette
.export shutdown_run,shutdown_begin,shutdown_finish,shutdown_audio
.export shutdown_tick,shutdown_event,shutdown_pad,shutdown_ready
.export shutdown_previous_pad,shutdown_sound_ticks,shutdown_period

PPUCTRL=$2000
PPUMASK=$2001
PPUSTATUS=$2002
PPUSCROLL=$2005
PPUADDR=$2006
PPUDATA=$2007

; Gameplay has ended. Reboot clears these temporary zero-page aliases before
; restoring the runtime, including all abandoned upload and input state.
shutdown_tick=$00
shutdown_event=$01
shutdown_pad=$02             ; Shared with read_pad's boot_pad alias.
shutdown_pointer=$03
shutdown_previous_pad=$05
shutdown_sound_ticks=$06
shutdown_period=$07
shutdown_ready=$09

.segment "BOOTDATA"
.include "../assets/shutdown.inc"
shutdown_nametable: .incbin "../assets/shutdown-nametable.rle"
shutdown_lines: .incbin "../assets/shutdown-lines.bin"

.proc shutdown_run
    lda #0
    sta shutdown_tick
    sta shutdown_event
    sta shutdown_ready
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
    lda initial_palette,x
    sta PPUDATA
    inx
    cpx #32
    bne @palette
    lda #$20
    sta PPUADDR
    lda #0
    sta PPUADDR
    lda #<shutdown_nametable
    ldy #>shutdown_nametable
    jsr presentation_unpack
    lda #$10                ; Require release after the eventual prompt.
    sta shutdown_previous_pad
    lda #48
    sta shutdown_sound_ticks
    lda #192
    sta shutdown_period
    lda #0
    sta shutdown_period+1
    jsr boot_wait_vblank
    lda #0
    sta PPUSCROLL
    sta PPUSCROLL
    sta PPUCTRL
    lda #$0e
    sta PPUMASK
    lda #$08                ; Software pitch envelope, sweep disabled.
    sta $4005
    lda #$02                ; Pulse2 owns the shutdown sound.
    sta $4015
.endproc

shutdown_begin:
    jsr boot_wait_vblank
    lda shutdown_tick
    cmp #SHUTDOWN_DURATION
    bcs @scroll
    inc shutdown_tick
    ldx shutdown_event
    cpx #SHUTDOWN_EVENT_COUNT
    bcs @scroll
    lda shutdown_tick
    cmp shutdown_event_frames,x
    bne @scroll
    lda shutdown_event_data_lo,x
    sta shutdown_pointer
    lda shutdown_event_data_hi,x
    sta shutdown_pointer+1
    lda shutdown_event_address_hi,x
    sta PPUADDR
    lda shutdown_event_address_lo,x
    sta PPUADDR
    ldy #0
@row:
    lda (shutdown_pointer),y
    sta PPUDATA
    iny
    cpy #32
    bne @row
    inc shutdown_event
@scroll:
    bit PPUSTATUS
    lda #0
    sta PPUSCROLL
    sta PPUSCROLL
    sta PPUCTRL
    jsr shutdown_audio
    jsr read_pad
    and #$10
    tax
    lda shutdown_ready
    bne @input
    lda shutdown_tick
    cmp #SHUTDOWN_DURATION
    bcc @next
    lda #1
    sta shutdown_ready
    jmp shutdown_begin
@input:
    txa
    beq @released
    lda shutdown_previous_pad
    beq shutdown_finish
@released:
    stx shutdown_previous_pad
@next:
    jmp shutdown_begin

shutdown_finish:
    lda #0
    sta PPUMASK
    sta $4015
    jsr boot_clear_runtime
    jmp boot_finish

; All sound work follows the final PPU access for the refresh. The descending
; tone lasts48 refreshes and fades from volume12 to1 before becoming silent.
.proc shutdown_audio
    lda shutdown_sound_ticks
    beq silent
    sec
    sbc #1
    lsr
    lsr
    clc
    adc #1
    ora #$70                ; 25% duty, length halt, constant-volume envelope.
    sta $4004
    lda shutdown_period
    sta $4006
    lda shutdown_period+1
    sta $4007
    clc
    lda shutdown_period
    adc #24
    sta shutdown_period
    bcc :+
    inc shutdown_period+1
:
    dec shutdown_sound_ticks
    rts
silent:
    lda #$30
    sta $4004
    rts
.endproc
