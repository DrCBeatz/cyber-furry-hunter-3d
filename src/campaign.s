; MMC1 32 KiB windows keep each mission's tested code and data together.
; This bridge occupies identical addresses in every upper 16 KiB bank.
; Shared screens tail-dispatch across banks; only helper windows mirror runtime.
.setcpu "6502"
.import reset,briefing_entry,runtime_resume
.export campaign_reset,campaign_continue,campaign_select_runtime
.export campaign_select_presentation,campaign_write_prg,campaign_mission
.export campaign_enter_presentation,campaign_resume_runtime

.assert MISSION_ID < 4,error,"Campaign supports four mission images"
campaign_mission=$7fff
RUNTIME_BANK=MISSION_ID*4
PRESENTATION_BANK=2
NEXT_MISSION=(MISSION_ID+1) .mod 4
START_MISSION=0 ; The complete campaign starts with Mission01.

.segment "CAMPAIGN"
campaign_reset:
    sei
    cld
    ldx #$ff
    txs
    inx
    stx $2000
    stx $2001
    stx $4010
    stx $4015
    lda #$40
    sta $4017
    ; Force the MMC1's fixed-last mode before selecting bank zero. The
    ; subsequent control write enters 32 KiB mode and lands in Mission 01's
    ; identical bridge before selecting the direct-start mission below.
    lda #$80
    sta $8000
    lda #0
    jsr campaign_write_prg
    lda #$03                ; 32 KiB PRG, 8 KiB CHR, horizontal nametables.
    ldx #5
@control:
    sta $8000
    lsr
    dex
    bne @control
    lda #0
    ldx #5
@chr0:
    sta $a000
    dex
    bne @chr0
    ldx #5
@chr1:
    sta $c000
    dex
    bne @chr1
    lda #START_MISSION
    sta campaign_mission
    lda #(START_MISSION*4)
    ; Reassert the pair after changing mode. This also supports emulators
    ; which defer PRG remapping until the PRG register is written again.
    jsr campaign_write_prg
    jmp reset

; Runtime/helper windows retain valid caller addresses. Shared presentation
; requires the explicit tail-dispatch entries below, never a bank-local RTS.
campaign_select_runtime:
    lda #RUNTIME_BANK
    jmp campaign_write_prg

campaign_select_presentation:
    lda #PRESENTATION_BANK
    jmp campaign_write_prg

campaign_continue:
    ; Completion has disabled rendering and NMI. Enter the destination's
    ; briefing through the shared bridge, discarding the previous stack in
    ; briefing_entry. That mission initializes its own RAM and full health.
    lda #NEXT_MISSION
    sta campaign_mission
    lda #(NEXT_MISSION*4)
    jsr campaign_write_prg
    jmp briefing_entry

; These instructions and entry addresses are identical in every upper bank.
; The final JMP operand is fetched only after the destination window is live.
campaign_enter_presentation:
    lda #PRESENTATION_BANK
    jsr campaign_write_prg
    jmp $8000

campaign_resume_runtime:
    lda campaign_mission
    asl
    asl
    jsr campaign_write_prg
    lda $7ff9              ; Held buttons from the shared briefing.
    jmp runtime_resume

campaign_write_prg:
    ldx #5
@write:
    sta $e000
    lsr
    dex
    bne @write
    rts
