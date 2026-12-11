; Campaign reward: approved Chungus portrait with its small visor scan.
; Gameplay remains stopped. A tiny NMI clock avoids missed refreshes from
; polling PPUSTATUS across its hardware vblank-flag suppression window.
.export reveal_run,reveal_loop,reveal_finish,reveal_ready
.export reveal_frame,reveal_tick,reveal_previous_pad
.export reveal_clock,reveal_seen_clock,reveal_wait_vblank
.export reveal_text_index,reveal_text_delay,reveal_text_done,reveal_typewriter
.export reveal_chr,reveal_nt,reveal_palette,reveal_addr_hi,reveal_addr_lo
.export reveal_frame_lo,reveal_frame_hi,reveal_frames
.export REVEAL_FRAME_COUNT,REVEAL_TICKS_PER_FRAME,REVEAL_UPDATE_COUNT
.export REVEAL_TEXT_COUNT,REVEAL_TEXT_INITIAL_DELAY,REVEAL_PROMPT_COUNT
.export reveal_text_addr_hi,reveal_text_addr_lo,reveal_text_tiles,reveal_text_waits
.export reveal_prompt_addr_hi,reveal_prompt_addr_lo,reveal_prompt_tiles

; Presentation-only aliases; read_pad owns $02 and the decoder owns $03/$04.
; boot_clear_runtime clears all of them before the replay briefing.
reveal_tick=$00
reveal_frame=$01
reveal_pointer=$03
reveal_previous_pad=$05
reveal_ready=$06
reveal_text_index=$07
reveal_text_delay=$08
; Remains zero through typing and the post-message pause; one means the replay
; prompt has been published. Index==REVEAL_TEXT_COUNT marks the pause phase.
reveal_text_done=$09
; Private to the reveal. Replay clears the complete zero page before its
; briefing. Other presentation modes cannot alter these through NMI.
reveal_clock=$10
reveal_seen_clock=$11

.segment "SERVICE"

.proc reveal_run
    lda #0
    sta PPUCTRL
    sta PPUMASK
    sta $4015
    sta reveal_ready
    sta reveal_tick
    sta reveal_frame
    sta reveal_clock
    sta reveal_seen_clock
    sta reveal_text_index
    sta reveal_text_delay
    sta reveal_text_done
    bit PPUSTATUS
    sta PPUADDR
    sta PPUADDR
    lda #<reveal_chr
    ldy #>reveal_chr
    jsr presentation_unpack
    lda #$3f
    sta PPUADDR
    lda #0
    sta PPUADDR
    ldx #0
@palette:
    lda reveal_palette,x
    sta PPUDATA
    inx
    cpx #32
    bne @palette
    lda #$20
    sta PPUADDR
    lda #0
    sta PPUADDR
    lda #<reveal_nt
    ldy #>reveal_nt
    jsr presentation_unpack
    lda #REVEAL_TEXT_INITIAL_DELAY
    sta reveal_text_delay
    jsr boot_wait_vblank
    jsr reveal_scroll
    lda #$0a                  ; Background only, including the leftmost8px.
    sta PPUMASK
    ; Capture held Start only after loading and display setup are complete.
    ; Even a press during the last blank frame cannot skip the reveal.
    jsr read_pad
    and #$10
    sta reveal_previous_pad
    lda #1
    sta reveal_ready
    lda #REVEAL_PRESENTATION_KIND
    sta presentation_kind
    lda #$80                  ; Background table0; reveal clock NMI enabled.
    sta PPUCTRL
.endproc

reveal_loop:
    jsr reveal_wait_vblank
    inc reveal_tick
    lda reveal_tick
    cmp #REVEAL_TICKS_PER_FRAME
    bcc @text
    lda #0
    sta reveal_tick
    inc reveal_frame
    lda reveal_frame
    cmp #REVEAL_FRAME_COUNT
    bcc :+
    lda #0
    sta reveal_frame
:
    tax
    lda reveal_frame_lo,x
    sta reveal_pointer
    lda reveal_frame_hi,x
    sta reveal_pointer+1
    ldy #0
@tile:
    lda reveal_addr_hi,y
    sta PPUADDR
    lda reveal_addr_lo,y
    sta PPUADDR
    lda (reveal_pointer),y
    sta PPUDATA
    iny
    cpy #REVEAL_UPDATE_COUNT
    bne @tile
@text:
    jsr reveal_typewriter
@input:
    jsr reveal_scroll
    jsr read_pad
    and #$10
    tax
    lda reveal_text_done
    beq @remember
    txa
    beq @remember
    lda reveal_previous_pad
    beq reveal_finish
@remember:
    stx reveal_previous_pad
    jmp reveal_loop

; Runs once per reveal clock, after any visor update. The final letter's wait
; holds the complete message before the eleven replay-prompt cells appear.
; Spaces are ordinary blank-tile events, retaining the authored cadence.
.proc reveal_typewriter
    lda reveal_text_done
    bne done
    lda reveal_text_delay
    beq character
    dec reveal_text_delay
    bne done
character:
    ldx reveal_text_index
    cpx #REVEAL_TEXT_COUNT
    beq show_prompt
    lda reveal_text_addr_hi,x
    sta PPUADDR
    lda reveal_text_addr_lo,x
    sta PPUADDR
    lda reveal_text_tiles,x
    sta PPUDATA
    lda reveal_text_waits,x
    sta reveal_text_delay
    inc reveal_text_index
    rts
show_prompt:
    ldx #0
prompt:
    lda reveal_prompt_addr_hi,x
    sta PPUADDR
    lda reveal_prompt_addr_lo,x
    sta PPUADDR
    lda reveal_prompt_tiles,x
    sta PPUDATA
    inx
    cpx #REVEAL_PROMPT_COUNT
    bne prompt
    ; Consume Start on this publication refresh, even if it was newly pressed.
    ; The complete screen must be displayed before a later fresh press exits.
    lda #$10
    sta reveal_previous_pad
    lda #1
    sta reveal_text_done
done:
    rts
.endproc

reveal_finish:
    lda #0
    sta PPUCTRL               ; Stop the reveal clock before clearing aliases.
    sta presentation_kind
    sta reveal_ready
    sta PPUMASK
    sta $4015
    sta campaign_mission
    jsr boot_clear_runtime
    jmp briefing_run

.proc reveal_scroll
    bit PPUSTATUS
    lda #0
    sta PPUSCROLL
    sta PPUSCROLL
    rts
.endproc

.proc reveal_wait_vblank
@wait:
    lda reveal_clock
    cmp reveal_seen_clock
    beq @wait
    sta reveal_seen_clock
    rts
.endproc

.assert REVEAL_FRAME_COUNT>1, error, "Reveal animation needs multiple frames"
.assert REVEAL_FRAME_COUNT<256, error, "Reveal frame index is one byte"
.assert REVEAL_TICKS_PER_FRAME>0, error, "Reveal cadence must be positive"
.assert REVEAL_TICKS_PER_FRAME<256, error, "Reveal cadence is one byte"
.assert REVEAL_UPDATE_COUNT>0, error, "Reveal animation needs tile updates"
.assert REVEAL_TEXT_COUNT>0 .and REVEAL_TEXT_COUNT<256, error, "Reveal text index is one byte"
.assert REVEAL_TEXT_INITIAL_DELAY>0 .and REVEAL_TEXT_INITIAL_DELAY<256, error, "Reveal initial wait is one byte"
.assert REVEAL_PROMPT_COUNT>0 .and REVEAL_PROMPT_COUNT<256, error, "Reveal prompt index is one byte"
; At most40 cycles/cell plus600 cycles of clock, state, scroll and input work.
; The accepted assets need only15 cells even on the largest combined update.
.assert REVEAL_UPDATE_COUNT+REVEAL_PROMPT_COUNT+1<=40, error, "Reveal exceeds vblank transfer budget"
