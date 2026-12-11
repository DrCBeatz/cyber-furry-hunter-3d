; Mission02 capacitor boost. This changes recharge rate, never the CPU clock.
.setcpu "6502"
.import player_hp,encounter_state,encounter_objective
.importzp player_x,player_z,cache_valid
.export overdrive_reset,overdrive_update,overdrive_tick,overdrive_hud
.export overdrive_collected,overdrive_pending,overdrive_seconds
.export overdrive_subticks,overdrive_objective,overdrive_audio_event
OVERDRIVE_DURATION_SECONDS = 15
.export OVERDRIVE_X,OVERDRIVE_Z,OVERDRIVE_RADIUS
OVERDRIVE_X=48
OVERDRIVE_Z=84
OVERDRIVE_RADIUS=12
.assert OVERDRIVE_DURATION_SECONDS < 20, error, "Countdown digit split supports 01 through 19"

.segment "BSS"
overdrive_collected: .res 1
overdrive_pending: .res 1
overdrive_seconds: .res 1
overdrive_subticks: .res 1
overdrive_objective: .res 1
overdrive_audio_event: .res 1 ; 1 rising activation, 2 falling expiry.

.segment "BANKCODE"
.proc overdrive_reset
    lda #0
    sta overdrive_collected
    sta overdrive_pending
    sta overdrive_seconds
    sta overdrive_subticks
    sta overdrive_audio_event
    lda #6                  ; Mission02 briefing objective.
    sta overdrive_objective
    rts
.endproc

; Inclusive twelve-unit Q8.8 square around the bolt at (48,84).
; The whole square is on clear floor, away from the rack and room perimeter.
.proc overdrive_update
    lda overdrive_collected
    bne done
    lda player_hp
    beq done
    lda encounter_state
    cmp #2
    bcs done
    lda player_x+1
    cmp #(OVERDRIVE_X-OVERDRIVE_RADIUS)
    bcc done
    cmp #(OVERDRIVE_X+OVERDRIVE_RADIUS)
    bcc depth
    bne done
    lda player_x
    bne done
depth:
    lda player_z+1
    cmp #(OVERDRIVE_Z-OVERDRIVE_RADIUS)
    bcc done
    cmp #(OVERDRIVE_Z+OVERDRIVE_RADIUS)
    bcc collect
    bne done
    lda player_z
    bne done
collect:
    lda #1
    sta overdrive_collected
    lda #0
    sta cache_valid
    sta cache_valid+1
    ; Publish last: an intervening NMI cannot activate half a collection.
    lda #1
    sta overdrive_pending
done:
    rts
.endproc

; Only called by a live, unpaused gameplay NMI, after all PPU writes.
; Activation starts at15; precisely900 later active refreshes expire it.
.proc overdrive_tick
    lda overdrive_pending
    beq advance
    lda #0
    sta overdrive_pending
    lda #OVERDRIVE_DURATION_SECONDS
    sta overdrive_seconds
    lda #60
    sta overdrive_subticks
    lda #1
    sta overdrive_audio_event
    rts
advance:
    lda overdrive_seconds
    beq done
    dec overdrive_subticks
    bne done
    dec overdrive_seconds
    beq expire
    lda #60
    sta overdrive_subticks
done:
    rts
expire:
    lda #2
    sta overdrive_audio_event
    rts
.endproc

; The existing objective transaction publishes the countdown as a complete
; 16-cell row. It never adds work to a full pattern-upload interrupt.
.proc overdrive_hud
    lda encounter_objective
    ldx overdrive_seconds
    beq store
    lda encounter_state
    cmp #2
    bcs normal
    txa
    clc
    adc #6
    bne store
normal:
    lda encounter_objective
store:
    sta overdrive_objective
    rts
.endproc

; Called instead of the ordinary objective row when its cached key is7..21.
; Split two decimal digits for01..19 without an eight-bit row-table wrap.
.export overdrive_upload
.import digit_tiles
.proc overdrive_upload
    sec
    sbc #6
    tay
    .repeat 12,I
        lda overdrive_prefix+I
        sta $2007
    .endrepeat
    ldx #0
    cpy #10
    bcc digits
    inx
    tya
    sec
    sbc #10
    tay
digits:
    lda digit_tiles,x
    sta $2007
    lda digit_tiles,y
    sta $2007
    lda #0
    sta $2007
    sta $2007
    rts
overdrive_prefix: .incbin "../assets/overdrive-prefix.bin"
.endproc
