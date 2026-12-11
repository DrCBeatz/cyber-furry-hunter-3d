; Static full-screen mission terminal in presentation bank1.
; A fresh Start press restores the gameplay display and enters the mission.
.setcpu "6502"
.import boot_load_chr,presentation_unpack,boot_wait_vblank,boot_runtime_restore,read_pad
.import presentation_palette,encounter_state,guide_run
.export briefing_run,briefing_begin,briefing_finish
.export briefing_ready,briefing_previous_pad,briefing_nametable

PPUCTRL=$2000
PPUMASK=$2001
PPUSTATUS=$2002
PPUSCROLL=$2005
PPUADDR=$2006
PPUDATA=$2007

; Valid only during this presentation, with init_done clear. boot_restored
; clears these aliases before the fixed runtime initializer uses zero page.
briefing_previous_pad=$05
briefing_ready=$0a

.segment "BOOTDATA"
briefing_nametable: .incbin "../assets/briefing-nametable.rle"

.proc briefing_run
    lda #0
    sta briefing_ready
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
    lda #<briefing_nametable
    ldy #>briefing_nametable
    jsr presentation_unpack
    lda #4
    sta encounter_state
    jsr read_pad
    sta briefing_previous_pad
    jsr boot_wait_vblank
    bit PPUSTATUS
    lda #0
    sta PPUSCROLL
    sta PPUSCROLL
    sta PPUCTRL
    lda #$0e
    sta PPUMASK
.endproc

briefing_begin:
    jsr boot_wait_vblank
    lda #1
    sta briefing_ready
    jsr read_pad
    tax
    lda briefing_previous_pad
    eor #$ff
    and $02                  ; Fresh transitions for Start and Select.
    stx briefing_previous_pad
    pha
    and #$10
    beq :+
    pla
    jmp briefing_finish
:
    pla
    and #$20
    beq briefing_begin
    jmp guide_run

briefing_finish:
    lda #0
    sta briefing_ready
    sta PPUMASK
    jmp boot_runtime_restore
