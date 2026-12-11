; The final report uses the existing stopped-gameplay font and palette.
; It is reached only after Mission04's successful extraction and results.
; One character is written per two polled refreshes. No gameplay or NMI runs.
.export ending_run,ending_begin,ending_finish,ending_ready
.export ending_line,ending_character,ending_previous_pad,ending_delay
.export ending_lines,ending_fixed,ending_character_count

; Presentation-only aliases: boot_clear_runtime clears them before replay.
; $02 is read_pad's scratch, and $03/$04 remain its shared data pointer.
ending_line=$01
ending_pointer=$03
ending_previous_pad=$05
ending_character=$06
ending_delay=$07
ending_ready=$08

.segment "SERVICE"

.proc ending_run
    lda #0
    sta PPUCTRL
    sta PPUMASK
    sta $4015
    sta ending_line
    sta ending_character
    sta ending_delay
    sta ending_ready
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
    lda ending_fixed,x
    sta PPUDATA
    inx
    cpx #64
    bne @fixed
    jsr read_pad
    and #$10
    sta ending_previous_pad
    jsr boot_wait_vblank
    bit PPUSTATUS
    lda #0
    sta PPUSCROLL
    sta PPUSCROLL
    sta PPUCTRL
    lda #$0e
    sta PPUMASK
.endproc

ending_begin:
    jsr boot_wait_vblank
    lda ending_ready
    bne @input
    lda ending_delay
    beq @character
    dec ending_delay
    jmp @input
@character:
    ldx ending_line
    lda ending_data_lo,x
    sta ending_pointer
    lda ending_data_hi,x
    sta ending_pointer+1
    ; Each text line fits inside one nametable row; no low-byte carry is
    ; possible when advancing from its authored column to its last character.
    lda ending_address_hi,x
    sta PPUADDR
    lda ending_address_lo,x
    clc
    adc ending_character
    sta PPUADDR
    ldy ending_character
    lda (ending_pointer),y
    sta PPUDATA
    inc ending_character
    lda #ENDING_CHARACTER_DELAY
    sta ending_delay
    lda ending_character
    cmp ending_character_count,x
    bne @input
    inc ending_line
    lda #0
    sta ending_character
    lda #ENDING_LINE_DELAY
    sta ending_delay
    lda ending_line
    cmp #ENDING_LINE_COUNT
    bne @input
    lda #1
    sta ending_ready
@input:
    bit PPUSTATUS
    lda #0
    sta PPUSCROLL
    sta PPUSCROLL
    sta PPUCTRL
    jsr read_pad
    and #$10
    tax
    lda ending_ready
    beq @remember
    txa
    beq @remember
    lda ending_previous_pad
    beq ending_finish
@remember:
    stx ending_previous_pad
    jmp ending_begin

ending_finish:
    jmp reveal_run
